# How a purchase scenario fares against the projection: loan, payment, fees,
# the cash needed up front and the monthly leftover afterwards.
class HousePlan::ScenarioEvaluation
  # Transfer + mortgage registration fees: 0.01% while the government measure
  # lasts, otherwise a 2% transfer fee split with the seller (1% for the buyer)
  # and 1% of the loan for the mortgage registration.
  REDUCED_FEE_RATE = BigDecimal("0.0001")
  NORMAL_FEE_RATE = BigDecimal("0.01")

  # Monthly leftover below this is "tight" even when it stays positive.
  TIGHT_SURPLUS = 3000

  attr_reader :scenario, :plan, :projection

  def initialize(scenario:, plan:, projection:)
    @scenario = scenario
    @plan = plan
    @projection = projection
  end

  def loan
    @loan ||= [ scenario.house_price.to_d - scenario.down_payment.to_d, 0 ].max
  end

  def payment
    @payment ||= HousePlan::Mortgage.payment(loan, scenario.annual_rate, scenario.years)
  end

  def fees_reduced?
    plan.gov_measure_end.present? && scenario.purchase_month <= plan.gov_measure_end
  end

  def fees
    rate = fees_reduced? ? REDUCED_FEE_RATE : NORMAL_FEE_RATE
    (scenario.house_price.to_d + loan) * rate
  end

  def cash_needed
    scenario.down_payment.to_d + scenario.other_costs.to_d + fees
  end

  # The reserve covers living costs plus the new housing costs, not
  # savings-type expenses.
  def emergency_reserve
    (plan.living_expense.to_d + scenario.extra_monthly.to_d + payment) * plan.emergency_months
  end

  # Projected cash at the end of the month before purchase, plus lump sums
  # arriving in the purchase month. Nil when the purchase falls outside the
  # projection.
  def cash_available
    return @cash_available if defined?(@cash_available)

    previous = projection.row_for(HousePlan::Month.add(scenario.purchase_month, -1))
    previous_balance = if previous
      previous.balance
    elsif scenario.purchase_month == plan.start_month
      plan.starting_cash.to_d
    end

    @cash_available = previous_balance && previous_balance + (projection.row_for(scenario.purchase_month)&.lump_sum || 0)
  end

  def cash_left
    cash_available && cash_available - cash_needed
  end

  # Monthly leftover after mortgage and extra costs, for each month from
  # purchase to the end of the projection.
  def surpluses
    @surpluses ||= projection.rows
                             .select { |row| row.month >= scenario.purchase_month }
                             .map { |row| row.monthly_savings - payment - scenario.extra_monthly.to_d }
  end

  def surplus_at_purchase
    surpluses.first
  end

  def min_surplus
    surpluses.min
  end

  def max_surplus
    surpluses.max
  end

  def payment_pct_of_net
    pct_of(plan.net_income)
  end

  def payment_pct_of_gross
    pct_of(plan.gross_income)
  end

  # First month the projected cash covers the cash needed plus the reserve.
  def ready_month
    target = cash_needed + emergency_reserve
    projection.rows.find { |row| row.balance >= target }&.month
  end

  def status
    if cash_left.nil? || cash_left.negative? || (min_surplus && min_surplus.negative?)
      :short
    elsif cash_left < emergency_reserve || (min_surplus && min_surplus < TIGHT_SURPLUS)
      :tight
    else
      :ok
    end
  end

  private
    def pct_of(income)
      income.to_d.positive? ? payment / income.to_d * 100 : 0.to_d
    end
end
