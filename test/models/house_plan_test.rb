require "test_helper"

class HousePlanTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    @family = families(:dylan_family)
    @plan = HousePlan.for(@family)
  end

  test "for creates the family's plan once, in the family currency" do
    assert_equal @family.primary_currency_code, @plan.currency
    assert_equal Date.current.beginning_of_month, @plan.start_month
    assert_no_difference "HousePlan.count" do
      assert_equal @plan, HousePlan.for(@family)
    end
  end

  test "months assigned as YYYY-MM are stored as the first of the month" do
    @plan.update!(start_month: "2026-10", gov_measure_end: "2027-06")

    assert_equal Date.new(2026, 10, 1), @plan.reload.start_month
    assert_equal Date.new(2027, 6, 1), @plan.gov_measure_end
  end

  test "rejects an empty or oversized projection" do
    assert_not @plan.update(horizon_months: 0)
    assert_not @plan.update(horizon_months: HousePlan::MAX_HORIZON_MONTHS + 1)
  end

  test "savings accounts must be assets of the family" do
    assert @plan.update(savings_account_ids: [ accounts(:depository).id ])

    assert_not HousePlanAccount.new(house_plan: @plan, account: accounts(:credit_card)).valid?
    foreign = Account.create!(family: families(:empty), name: "Elsewhere", balance: 0, currency: "USD", accountable: Depository.new)
    assert_not HousePlanAccount.new(house_plan: @plan, account: foreign).valid?
  end

  test "projection runs over the plan's items" do
    @plan.update!(start_month: "2026-10", starting_cash: 1_000, horizon_months: 3)
    @plan.items.create!(name: "Salary", kind: "income", amount: 500, start_month: "2026-10")
    @plan.items.create!(name: "Rent", kind: "expense", amount: 200, start_month: "2026-11", end_month: "2026-11")

    assert_equal [ 1_500, 1_800, 2_300 ], @plan.projection.rows.map(&:balance)
  end

  test "comfort and bank payments are shares of income" do
    @plan.update!(net_income: 43_000, gross_income: 45_000, comfort_pct: 30, bank_dsr_min_pct: 40, bank_dsr_max_pct: 50)

    assert_equal 12_900, @plan.comfort_payment
    assert_equal 18_000, @plan.bank_min_payment
    assert_equal 22_500, @plan.bank_max_payment
  end

  test "a hand-entered balance overrides the one read from the accounts" do
    account = Account.create!(family: @family, name: "House fund", balance: 0, currency: "USD", accountable: Depository.new)
    @plan.update!(start_month: Date.current.beginning_of_month << 1, savings_account_ids: [ account.id ])
    create_balance(account: account, date: Date.current, balance: 9_000)
    @plan.actuals.create!(month: Date.current.beginning_of_month << 1, balance: 1_234)

    balances = @plan.actual_balances(users(:family_admin))

    assert_equal 1_234, balances[Date.current.beginning_of_month << 1]
    assert_equal 9_000, balances[Date.current.beginning_of_month]
  end

  test "money fields beyond the column range are invalid instead of raising" do
    assert_not @plan.update(starting_cash: 10**15)
    assert_not @plan.items.new(name: "x", kind: "income", amount: 10**15, start_month: "2026-10").valid?
    assert_not @plan.actuals.new(month: "2026-10", balance: -(10**15)).valid?
    assert_not @plan.scenarios.new(name: "x", purchase_month: "2026-10", house_price: 10**15).valid?
  end

  test "an unknown item kind is invalid instead of raising" do
    item = @plan.items.new(name: "x", kind: "bogus", amount: 1, start_month: "2026-10")

    assert_not item.valid?
    assert_includes item.errors.attribute_names, :kind
  end

  test "lump sum items have no end month" do
    item = @plan.items.create!(name: "Bonus", kind: "lump_sum", amount: 10, start_month: "2026-10", end_month: "2027-01")

    assert_nil item.end_month
  end

  test "an item cannot end before it starts" do
    item = @plan.items.new(name: "Rent", kind: "expense", amount: 1, start_month: "2026-10", end_month: "2026-09")

    assert_not item.valid?
    assert_includes item.errors.attribute_names, :end_month
  end

  test "an item can only be linked to the family's categories" do
    other_category = Category.create!(name: "Elsewhere", family: families(:empty))
    item = @plan.items.new(name: "Rent", kind: "expense", amount: 1, start_month: "2026-10", categories: [ other_category ])

    assert_not item.valid?
    assert_includes item.errors.attribute_names, :categories
  end

  test "a scenario needs a positive price and a sane term" do
    scenario = @plan.scenarios.new(name: "A", purchase_month: "2028-02", house_price: 0, years: 80)

    assert_not scenario.valid?
    assert_includes scenario.errors.attribute_names, :house_price
    assert_includes scenario.errors.attribute_names, :years
  end

  test "one actual per month" do
    @plan.actuals.create!(month: "2026-10", balance: 5)

    assert_not @plan.actuals.new(month: "2026-10-20", balance: 6).valid?
  end
end
