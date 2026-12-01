require "test_helper"

class HousePlan::ScenarioEvaluationTest < ActiveSupport::TestCase
  Plan = Struct.new(:start_month, :starting_cash, :horizon_months, :gov_measure_end, :living_expense, :emergency_months,
                    :net_income, :gross_income, keyword_init: true)
  Item = Struct.new(:kind, :amount, :start_month, :end_month, keyword_init: true)
  Scenario = Struct.new(:purchase_month, :house_price, :down_payment, :other_costs, :annual_rate, :years, :extra_monthly,
                        keyword_init: true)

  def month(year, month)
    Date.new(year, month, 1)
  end

  # 30,000 saved a month from 100,000 in hand: the balance at the end of month
  # number n (1-based, from 2026-10) is 100,000 + 30,000 * n.
  setup do
    @plan = Plan.new(start_month: month(2026, 10), starting_cash: 100_000, horizon_months: 24, gov_measure_end: month(2027, 6),
                     living_expense: 10_000, emergency_months: 3, net_income: 40_000, gross_income: 45_000)
    @projection = HousePlan::Projection.new(@plan, [
      Item.new(kind: "income", amount: 40_000, start_month: month(2026, 10), end_month: nil),
      Item.new(kind: "expense", amount: 10_000, start_month: month(2026, 10), end_month: nil)
    ])
  end

  def evaluate(**overrides)
    scenario = Scenario.new(**{ purchase_month: month(2027, 10), house_price: 1_000_000, down_payment: 200_000,
                                other_costs: 50_000, annual_rate: 0, years: 10, extra_monthly: 2_000 }.merge(overrides))
    HousePlan::ScenarioEvaluation.new(scenario: scenario, plan: @plan, projection: @projection)
  end

  test "loan, payment and shares of income" do
    evaluation = evaluate

    assert_equal 800_000, evaluation.loan
    assert_in_delta 6666.67, evaluation.payment, 0.01
    assert_in_delta 16.67, evaluation.payment_pct_of_net, 0.01
    assert_in_delta 14.81, evaluation.payment_pct_of_gross, 0.01
  end

  test "the loan is never negative" do
    assert_equal 0, evaluate(down_payment: 1_500_000).loan
  end

  test "normal fees are 1% of the price and 1% of the loan" do
    evaluation = evaluate

    assert_not evaluation.fees_reduced?
    assert_equal 18_000, evaluation.fees
    assert_equal 268_000, evaluation.cash_needed
  end

  test "fees drop to 0.01% while the government measure lasts" do
    evaluation = evaluate(purchase_month: month(2027, 6))

    assert evaluation.fees_reduced?
    assert_equal 180, evaluation.fees
  end

  test "there is no reduced fee without a government measure" do
    @plan.gov_measure_end = nil

    assert_not evaluate(purchase_month: month(2027, 1)).fees_reduced?
  end

  test "the emergency reserve covers living costs, extra costs and the payment" do
    assert_in_delta 56_000, evaluate.emergency_reserve, 0.01
  end

  test "cash available is the balance at the end of the month before purchase" do
    evaluation = evaluate

    assert_equal 460_000, evaluation.cash_available
    assert_equal 192_000, evaluation.cash_left
  end

  test "lump sums arriving in the purchase month count as available" do
    @projection = HousePlan::Projection.new(@plan, [
      Item.new(kind: "income", amount: 40_000, start_month: month(2026, 10), end_month: nil),
      Item.new(kind: "expense", amount: 10_000, start_month: month(2026, 10), end_month: nil),
      Item.new(kind: "lump_sum", amount: 25_000, start_month: month(2027, 10), end_month: nil)
    ])

    assert_equal 485_000, evaluate.cash_available
  end

  test "buying in the plan's first month uses the starting cash" do
    assert_equal 100_000, evaluate(purchase_month: month(2026, 10)).cash_available
  end

  test "a purchase outside the projection has no cash figures" do
    evaluation = evaluate(purchase_month: month(2040, 1))

    assert_nil evaluation.cash_available
    assert_nil evaluation.cash_left
    assert_nil evaluation.min_surplus
    assert_equal :short, evaluation.status
  end

  test "monthly leftover after payment and extra costs" do
    evaluation = evaluate

    assert_in_delta 21_333.33, evaluation.surplus_at_purchase, 0.01
    assert_in_delta 21_333.33, evaluation.min_surplus, 0.01
    assert_in_delta 21_333.33, evaluation.max_surplus, 0.01
  end

  test "ready month is the first month cash covers the need plus the reserve" do
    assert_equal month(2027, 5), evaluate.ready_month
  end

  test "never ready when the projection never covers the need" do
    assert_nil evaluate(house_price: 90_000_000, down_payment: 80_000_000).ready_month
  end

  test "status ok when cash and monthly leftover are comfortable" do
    assert_equal :ok, evaluate.status
  end

  test "status tight when the cash left is below the reserve" do
    evaluation = evaluate(other_costs: 222_000)

    assert_equal 20_000, evaluation.cash_left
    assert_equal :tight, evaluation.status
  end

  test "status tight when the monthly leftover is under 3,000" do
    assert_equal :tight, evaluate(extra_monthly: 21_000).status
  end

  test "status short when cash runs out" do
    assert_equal :short, evaluate(other_costs: 400_000).status
  end

  test "status short when the monthly leftover is negative" do
    assert_equal :short, evaluate(extra_monthly: 30_000).status
  end
end
