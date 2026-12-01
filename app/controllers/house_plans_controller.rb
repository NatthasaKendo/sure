class HousePlansController < ApplicationController
  include HousePlanScoped

  # Looking at the plan is allowed for guests; changing it is not.
  skip_before_action :require_non_guest!, only: :show

  CALCULATOR_DEFAULTS = { rate: "6", years: "30", price: "2500000", down: "500000" }.freeze
  # The calculator takes its figures from the URL, so they are bounded: a huge term
  # would make the annuity maths power a number to millions of months.
  CALCULATOR_LIMITS = { rate: 0..100, years: 1..50, price: 0..HousePlan::MAX_AMOUNT, down: 0..HousePlan::MAX_AMOUNT }.freeze

  def show
    @projection = @house_plan.projection
    @evaluations = @house_plan.scenarios.map { |scenario| @house_plan.evaluate(scenario) }
    @actual_balances = @house_plan.actual_balances(Current.user)
    @manual_actuals = @house_plan.actuals.index_by(&:month)
    @item_actuals = @house_plan.item_actuals(Current.user)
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
      @house_plan.savings_account_ids = linked_account_ids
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
      submitted = params.fetch(:calc, {}).permit(*CALCULATOR_DEFAULTS.keys).to_h.symbolize_keys.compact_blank
      submitted.to_h { |key, value| [ key, bounded(value.to_s.to_d, CALCULATOR_LIMITS.fetch(key)) ] }
    end

    # Rounded so a crafted value with thousands of digits can't make the exact
    # decimal mortgage maths slow; NaN/Infinity fall back to the minimum.
    def bounded(number, limits)
      number = limits.begin unless number.finite?
      number = number.round(4).clamp(limits.begin, limits.end)
      (number == number.to_i ? number.to_i : number).to_s
    end

    def selectable_accounts
      Current.user.accessible_accounts.assets.visible.alphabetically.to_a
    end

    # The links after this save. Only accounts the user can see may be added, so a
    # crafted id can't pull another member's private account into the plan, and
    # only links to accounts they can see may be removed: a link to someone
    # else's private account never shows in the form, so its absence from the
    # submission is not a request to drop it.
    def linked_account_ids
      ids = Array(params.dig(:house_plan, :savings_account_ids)).compact_blank
      submitted = Current.user.accessible_accounts.assets.visible.where(id: ids).pluck(:id)
      current = @house_plan.savings_account_ids
      hidden = current - Current.user.accessible_accounts.where(id: current).pluck(:id)
      hidden | submitted
    end
end
