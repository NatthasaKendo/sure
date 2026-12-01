# Month-end cash entered by hand. It overrides the balance read from the linked
# accounts for that month; clearing the field removes the override.
class HousePlanActualsController < ApplicationController
  include HousePlanScoped

  before_action :set_month

  def update
    if params.dig(:house_plan_actual, :balance).blank?
      @house_plan.actuals.where(month: @month).destroy_all
      return redirect_to_house_plan
    end

    actual = @house_plan.actuals.find_or_initialize_by(month: @month)
    actual.balance = params[:house_plan_actual][:balance]

    if actual.save
      redirect_to_house_plan
    else
      redirect_to_house_plan(alert: actual.errors.full_messages.to_sentence)
    end
  end

  def destroy
    @house_plan.actuals.where(month: @month).destroy_all
    redirect_to_house_plan
  end

  private
    def set_month
      @month = HousePlan::Month.parse(params[:month])
      head :not_found unless @month
    end
end
