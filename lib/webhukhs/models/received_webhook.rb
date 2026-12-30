# frozen_string_literal: true

require "state_machine_enum"

# Public namespace for Webhukhs runtime and configuration.
module Webhukhs
  # ActiveRecord model that stores received webhook requests for async processing.
  class ReceivedWebhook < ActiveRecord::Base
    self.implicit_order_column = "created_at"
    self.table_name = "received_webhooks"

    include StateMachineEnum

    before_create :ensure_id

    state_machine_enum :status do |s|
      s.permit_transition(:received, :processing)
      s.permit_transition(:processing, :failed_validation)
      s.permit_transition(:processing, :skipped)
      s.permit_transition(:processing, :processed)
      s.permit_transition(:processing, :error)
      # Back in line for another go. The three states a webhook can come to rest in without having
      # been processed - see #retry!
      s.permit_transition(:error, :received)
      s.permit_transition(:failed_validation, :received)
      s.permit_transition(:skipped, :received)

      s.after_committed_transition_to(:received) do |webhook|
        webhook.handler.enqueue(webhook)
      end
    end

    # Store the pertinent data from an ActionDispatch::Request into the webhook.
    #
    # @param action_dispatch_request [ActionDispatch::Request] request to persist
    # @return [void]
    def request=(action_dispatch_request)
      # Filter out all Rack-specific headers such as "rack.input" and the like. We are
      # only interested in the actual HTTP headers presented by the webserver. Mostly...
      headers = action_dispatch_request.env.filter_map do |header_name, header_value|
        if header_name.instance_of?(String) && header_name.upcase == header_name && header_value.instance_of?(String)
          # shortcut: scrubs invalid UTF-8 header bytes to U+FFFD for the JSON column, base64-wrap non-UTF-8 values if a sender ever signs raw obs-text headers
          [header_name, String.new(header_value, encoding: Encoding::UTF_8).scrub]
        end
      end.to_h

      # ...except the path parameters - they do not get parsed from the headers, but instead get set by Journey - the Rails
      # router - when the ActionDispatch::Request object gets instantiated. They need to be preserved separately in case the Webhukhs
      # controller gets mounted under a parametrized path - and the path component actually is a parameter that the webhook
      # handler either needs for validation or for processing
      headers["action_dispatch.request.path_parameters"] = action_dispatch_request.env.fetch("action_dispatch.request.path_parameters")

      # ...and the raw request body - because we already save it separately
      headers.delete("RAW_POST_DATA")

      # Verify the request body is not too large
      request_body_io = action_dispatch_request.env.fetch("rack.input")
      if request_body_io.size > Webhukhs.configuration.request_body_size_limit
        raise "Cannot accept the webhook as the request body is larger than #{Webhukhs.configuration.request_body_size_limit} bytes"
      end

      # Rails parses a form-encoded body into params before the handler gets the request, and
      # leaves the stream at its end - we would store an empty body without the rewind
      request_body_io.rewind
      write_attribute("body", request_body_io.read.b)
      write_attribute("request_headers", headers)
    ensure
      request_body_io.rewind
    end

    # A Webhukhs handler is, in a way, a tiny Rails controller which runs in a background job. To allow this,
    # we need to provide access not only to the webhook payload (the HTTP request body, usually), but also
    # to the rest of the HTTP request - such as headers and route params. For example, imagine you use
    # a system where your multiple tenants (users) may receive webhooks from the same sender. However, you
    # need to dispatch those webhooks to those particular tenants of your application. Instead of mounting
    # Webhukhs as an engine under a common route, you mount it like so:
    #
    #    post "/incoming-webhooks/:user_id/:service_id" => "webhukhs/receive_webhooks#create"
    #
    # This way, the tenant ID (the `user_id`) parameter is not going to be provided to you inside the webhook
    # payload, as the sender is not sending it to you at all. However, you do have that parameter in your
    # route. When processing the webhook, it is important for you to know which tenant has received the
    # webhook - so that you can manipulate their data, and not the data belonging to another tenant. With
    # validation, it is important too - in such a multitenant setup every user is likely to have their own,
    # specific signing secret that they have set up. To find that secret and compare the signature, you
    # need access to that `user_id` parameter.
    #
    # To allow access to these, Webhukhs allows the ActionDispatch::Request object to be persisted. The
    # persistence is not 1:1 - the Request is a fairly complex object, with lots of things injected into it
    # by the Rails stack. Not all of those injected properties (Rack headers) are marshalable, some of them
    # depend on the Rails application configuration, etc. However, we do retain the most important things
    # for webhooks to be correctly handled.
    #
    # * The HTTP request body
    # * The headers set by the webserver and the downstream proxies
    # * The request body and query string params, depending on the MIME type
    # * The route params. These are set by Journey (the Rails router) and cannot be reconstructed from a "bare" request
    #
    # While this reconstruction is best-effort it might not be lossless. For example, there might be no access
    # to Rack hijack, streaming APIs, the cookie jar or other more high-level Rails request access features.
    # You will, however, have the basics in place - such as the params, the request body, the path params
    # (as were decoded by your routes) etc. But it should be sufficient to do the basic tasks to process a webhook.
    #
    # @return [ActionDispatch::Request]
    def request
      env = request_headers.transform_values { |value| value.instance_of?(String) ? value.b : value }
      env["rack.input"] = StringIO.new(body.b)
      ActionDispatch::Request.new(env)
    end

    # Whether this webhook can be put back in line for processing.
    #
    # This is the state machine's own answer rather than a list of statuses kept somewhere else:
    # `processed` is done, `received` and `processing` are already on their way, and the three
    # resting states that did not get there permit the transition back.
    #
    # @return [Boolean]
    def retryable?
      status_may_transition_to?(:received)
    end

    # Puts the webhook back in line for processing, as if it had just arrived.
    #
    # Only the transition is performed here - the `received` hook on the state machine enqueues the
    # job, the same way it does for a webhook that just came in off the wire, so a retry goes
    # through the same validation and processing as the first attempt did.
    #
    # @return [void]
    # @raise [StateMachineEnum::InvalidTransition] if the webhook is not #retryable?
    def retry!
      ensure_status_may_transition_to!(:received)
      received!
    end

    # Instantiates the configured handler for this webhook.
    #
    # @return [Webhukhs::BaseHandler]
    def handler
      handler_module_name.constantize.new
    end

    private

    # Assigns a generated id when database does not auto-increment ids.
    #
    # @return [void]
    def ensure_id
      return if id.present?
      # let DB auto-increment handle it
      return if self.class.columns_hash.fetch("id").type == :integer

      self.id = if SecureRandom.respond_to?(:uuid_v7)
        # Ruby 3.3+ UUIDv7 keeps inserts more index-friendly than random UUIDv4.
        SecureRandom.uuid_v7
      else
        # Fallback for Rubies without UUIDv7 support.
        SecureRandom.uuid
      end
    end
  end
end
