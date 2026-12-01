require "test_helper"

class HousePlan::AccountActualsTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    @family = families(:dylan_family)
    @plan = HousePlan.for(@family)
    @plan.update!(start_month: "2026-08", currency: "USD")
    @savings = Account.create!(family: @family, name: "House fund", balance: 0, currency: "USD", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ @savings.id ])
  end

  def actuals(today: Date.new(2026, 11, 15))
    HousePlan::AccountActuals.new(@plan, user: users(:family_admin), today: today).by_month
  end

  test "reports the last balance of each month" do
    create_balance(account: @savings, date: Date.new(2026, 8, 30), balance: 100)
    create_balance(account: @savings, date: Date.new(2026, 8, 31), balance: 110)
    create_balance(account: @savings, date: Date.new(2026, 9, 30), balance: 200)
    create_balance(account: @savings, date: Date.new(2026, 10, 31), balance: 300)

    # November has no row yet, so October's closing balance is carried into it.
    assert_equal({ Date.new(2026, 8, 1) => 110, Date.new(2026, 9, 1) => 200, Date.new(2026, 10, 1) => 300, Date.new(2026, 11, 1) => 300 }, actuals)
  end

  test "the current month reports the latest balance up to today" do
    create_balance(account: @savings, date: Date.new(2026, 11, 10), balance: 400)
    create_balance(account: @savings, date: Date.new(2026, 11, 15), balance: 450)
    create_balance(account: @savings, date: Date.new(2026, 11, 20), balance: 999)

    assert_equal 450, actuals[Date.new(2026, 11, 1)]
  end

  test "months before the first balance are left out" do
    create_balance(account: @savings, date: Date.new(2026, 10, 5), balance: 300)

    assert_equal [ Date.new(2026, 10, 1), Date.new(2026, 11, 1) ], actuals.keys
  end

  test "a month with no row carries the previous balance forward" do
    create_balance(account: @savings, date: Date.new(2026, 8, 31), balance: 110)
    create_balance(account: @savings, date: Date.new(2026, 10, 31), balance: 300)

    assert_equal 110, actuals[Date.new(2026, 9, 1)]
  end

  test "sums every linked account" do
    other = Account.create!(family: @family, name: "Second fund", balance: 0, currency: "USD", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ @savings.id, other.id ])
    create_balance(account: @savings, date: Date.new(2026, 9, 30), balance: 200)
    create_balance(account: other, date: Date.new(2026, 9, 30), balance: 50)

    assert_equal 250, actuals[Date.new(2026, 9, 1)]
  end

  test "converts balances in another currency to the plan currency" do
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: Date.new(2026, 9, 30), rate: 2)
    euro = Account.create!(family: @family, name: "Euro fund", balance: 0, currency: "EUR", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ euro.id ])
    create_balance(account: euro, date: Date.new(2026, 9, 30), balance: 100)

    assert_equal 200, actuals[Date.new(2026, 9, 1)]
  end

  test "a member's private account stays out of other members' totals" do
    private_fund = Account.create!(family: @family, owner: users(:family_member), name: "Private fund", balance: 0,
                                   currency: "USD", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ @savings.id, private_fund.id ])
    create_balance(account: @savings, date: Date.new(2026, 9, 30), balance: 200)
    create_balance(account: private_fund, date: Date.new(2026, 9, 30), balance: 5_000)

    admin_view = HousePlan::AccountActuals.new(@plan, user: users(:family_admin), today: Date.new(2026, 11, 15)).by_month
    member_view = HousePlan::AccountActuals.new(@plan, user: users(:family_member), today: Date.new(2026, 11, 15)).by_month

    assert_equal 200, admin_view[Date.new(2026, 9, 1)]
    assert_equal 5_000, member_view[Date.new(2026, 9, 1)]
  end
  test "is empty without linked accounts" do
    @plan.update!(savings_account_ids: [])

    assert_empty actuals
  end
end
