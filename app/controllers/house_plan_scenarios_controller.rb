class HousePlanScenariosController < ApplicationController
  include HousePlanScoped

  before_action :set_scenario, only: %i[edit update destroy]

  def new
    @scenario = @house_plan.scenarios.new(
      purchase_month: HousePlan::Month.add(Date.current, 12),
      house_price: 2_500_000, down_payment: 250_000, other_costs: 150_000,
      annual_rate: 6, years: 30, extra_monthly: 3_500
    )
  end

  def create
    @scenario = @house_plan.scenarios.new(scenario_params)

    if @scenario.save
      redirect_to_house_plan(notice: t(".success"))
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @scenario.update(scenario_params)
      redirect_to_house_plan(notice: t(".success"))
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @scenario.destroy!
    redirect_to_house_plan(notice: t(".success"))
  end

  private
    def set_scenario
      @scenario = @house_plan.scenarios.find(params[:id])
    end

    def scenario_params
      params.require(:house_plan_scenario).permit(
        :name, :purchase_month, :house_price, :down_payment, :other_costs, :annual_rate, :years, :extra_monthly
      )
    end
end
