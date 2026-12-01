class HousePlansController < ApplicationController
  include HousePlanScoped

  # Looking at the plan is allowed for guests; changing it is not.
  skip_before_action :require_non_guest!, only: :show

  CALCULATOR_DEFAULTS = { rate: "6", years: "30", price: "2500000", down: "500000" }.freeze

  def show
    @projection = @house_plan.projection
    @evaluations = @house_plan.scenarios.map { |scenario| @house_plan.evaluate(scenario) }
    @actual_balances = @house_plan.actual_balances
    @manual_actuals = @house_plan.actuals.index_by(&:month)
    @item_actuals = @house_plan.item_actuals
    @calculator = CALCULATOR_DEFAULTS.merge(calculator_params)
    @affordability = @house_plan.affordability(annual_rate: @calculator[:rate], years: @calculator[:years],
                                               price: @calculator[:price], down_payment: @calculator[:down])
    @current_row = @projection.row_for(Date.current.beginning_of_month) || @projection.rows.first
    @latest_actual = latest_actual
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("house_plans.title"), nil ] ]
  end

  def edit
    @savings_accounts = selectable_accounts
  end

  def update
    # Linking accounts writes straight away, so a failed save has to undo it.
    saved = HousePlan.transaction do
      @house_plan.assign_attributes(house_plan_params)
      @house_plan.savings_account_ids = selected_account_ids
      @house_plan.save || raise(ActiveRecord::Rollback)
    end

    if saved
      redirect_to_house_plan(notice: t(".success"))
    else
      @savings_accounts = selectable_accounts
      render :edit, status: :unprocessable_entity
    end
  end

  private
    # The most recent month with a known balance, and how far it is from plan.
    def latest_actual
      month = @actual_balances.keys.max
      return unless month

      balance = @actual_balances[month]
      planned = @projection.row_for(month)&.balance
      { month: month, balance: balance, difference: planned && balance - planned }
    end

    def house_plan_params
      params.require(:house_plan).permit(
        :start_month, :starting_cash, :gross_income, :net_income, :comfort_pct,
        :bank_dsr_min_pct, :bank_dsr_max_pct, :emergency_months, :living_expense,
        :gov_measure_end, :horizon_months
      )
    end

    def calculator_params
      params.fetch(:calc, {}).permit(*CALCULATOR_DEFAULTS.keys).to_h.symbolize_keys.compact_blank
    end

    def selectable_accounts
      Current.user.accessible_accounts.assets.visible.alphabetically.to_a
    end

    # Only accounts the user can see may be linked, so a crafted id can't pull
    # another member's private account into the plan.
    def selected_account_ids
      ids = Array(params.dig(:house_plan, :savings_account_ids)).compact_blank
      Current.user.accessible_accounts.assets.visible.where(id: ids).pluck(:id)
    end
end
