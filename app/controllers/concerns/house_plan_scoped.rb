# Shared by the House Plan controllers: the family's plan, write access for
# non-guests, and the redirect that closes a modal form back onto the page.
module HousePlanScoped
  extend ActiveSupport::Concern

  included do
    before_action :require_non_guest!
    before_action :set_house_plan
  end

  private
    def set_house_plan
      @house_plan = HousePlan.for(Current.family)
    end

    # A form inside the modal frame can't navigate the page by itself, so the
    # turbo stream asks the page to redirect.
    def redirect_to_house_plan(notice: nil, alert: nil)
      flash[:notice] = notice if notice
      flash[:alert] = alert if alert

      respond_to do |format|
        format.html { redirect_to house_plan_path }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, house_plan_path) }
      end
    end
end
