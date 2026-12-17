# frozen_string_literal: true

require 'devise/strategies/base'

module Devise
  module Strategies
    class TwoFactorPamAuthenticatable < Authenticatable
      # Only accept credentials posted to the sign-in form, like Devise's own
      # database authentication does. Otherwise they could be sent along with
      # any request that authenticates the user, skipping the checks of the
      # sign-in flow (GHSA-32f6-v6fv-7vfh).
      def valid?
        valid_params_request? && valid_params? && mapping.to.respond_to?(:authenticate_with_pam)
      end

      def authenticate!
        resource = mapping.to.authenticate_with_pam(params[scope])

        if resource && !resource.two_factor_enabled?
          success!(resource)
        else
          fail(:invalid)
        end
      end

      protected

      def valid_params?
        params[scope].is_a?(Hash) && params[scope][:password].present?
      end
    end
  end
end

Warden::Strategies.add(:two_factor_pam_authenticatable, Devise::Strategies::TwoFactorPamAuthenticatable)
