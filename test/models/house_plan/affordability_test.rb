require "test_helper"

class HousePlan::AffordabilityTest < ActiveSupport::TestCase
  Plan = Struct.new(:net_income, :gross_income, :comfort_pct, :bank_dsr_min_pct, :bank_dsr_max_pct, keyword_init: true) do
    def comfort_payment = net_income * comfort_pct / 100
    def bank_min_payment = gross_income * bank_dsr_min_pct / 100
    def bank_max_payment = gross_income * bank_dsr_max_pct / 100
  end

  setup do
    @plan = Plan.new(net_income: 43_000.to_d, gross_income: 45_000.to_d, comfort_pct: 30.to_d, bank_dsr_min_pct: 40.to_d, bank_dsr_max_pct: 50.to_d)
  end

  def affordability(**overrides)
    HousePlan::Affordability.new(@plan, **{ annual_rate: 6, years: 30, price: 2_500_000, down_payment: 500_000 }.merge(overrides))
  end

  test "loan is price less down payment and never negative" do
    assert_equal 2_000_000, affordability.loan
    assert_equal 0, affordability(down_payment: 9_000_000).loan
  end

  test "payment and its share of net income" do
    assert_in_delta 11_991.01, affordability.payment, 0.01
    assert_in_delta 27.88, affordability.payment_pct_of_net, 0.01
  end

  test "payment per million" do
    assert_in_delta 5995.51, affordability.payment_per_million, 0.01
  end

  test "comfortable loan is what the comfort share of net income services" do
    loan = affordability.comfort_loan

    assert_in_delta 12_900, HousePlan::Mortgage.payment(loan, 6, 30), 0.001
    assert_in_delta 12_900 * 166.7916, loan, 1
  end

  test "bank ceiling uses the debt service ratio on gross income" do
    assert_in_delta 18_000 * 166.7916, affordability.bank_min_loan, 1
    assert_in_delta 22_500 * 166.7916, affordability.bank_max_loan, 1
  end

  test "share of net income is zero without net income" do
    @plan.net_income = 0.to_d

    assert_equal 0, affordability.payment_pct_of_net
  end
end
