require "test_helper"

class HousePlan::ItemActualsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:dylan_family)
    @plan = HousePlan.for(@family)
    @plan.update!(currency: "USD")
    @account = Account.create!(family: @family, name: "Everyday", balance: 0, currency: "USD", accountable: Depository.new)
    @food = categories(:food_and_drink)
    @salary = categories(:income)
    @today = Date.new(2021, 6, 15)
  end

  def expense_item(amount: 800)
    @plan.items.create!(name: "Food", kind: "expense", amount: amount, start_month: "2021-01", categories: [ @food ])
  end

  def spend(date, amount, category: @food)
    create_transaction(account: @account, date: date, amount: amount, category: category, currency: "USD")
  end

  def actuals
    HousePlan::ItemActuals.new(@plan.reload, user: users(:family_admin), today: @today)
  end

  test "averages the last three full months" do
    item = expense_item
    spend(Date.new(2021, 3, 5), 1_000)
    spend(Date.new(2021, 4, 5), 2_000)
    spend(Date.new(2021, 5, 5), 300)
    spend(Date.new(2021, 5, 20), 300)
    spend(Date.new(2021, 6, 2), 120)

    actual = actuals.for(item)

    assert_equal 1_200, actual.average
    assert_equal [ Date.new(2021, 3, 1), Date.new(2021, 4, 1), Date.new(2021, 5, 1) ], actual.months.map { |month| month[:month] }
    assert_equal 120, actual.this_month
  end

  test "a month with no activity at all is not averaged in" do
    item = expense_item
    spend(Date.new(2021, 4, 5), 2_000)
    spend(Date.new(2021, 5, 5), 1_000)

    assert_equal 1_500, actuals.for(item).average
  end

  test "a month with activity elsewhere counts as zero for the item" do
    item = expense_item
    spend(Date.new(2021, 4, 5), 3_000)
    spend(Date.new(2021, 5, 5), 50, category: nil)

    assert_equal 1_500, actuals.for(item).average
  end

  test "no average without any activity" do
    item = expense_item

    assert_nil actuals.for(item).average
  end

  test "income items sum inflows, which are negative entry amounts" do
    item = @plan.items.create!(name: "Salary", kind: "income", amount: 3_000, start_month: "2021-01", categories: [ @salary ])
    spend(Date.new(2021, 4, 25), -3_200, category: @salary)
    spend(Date.new(2021, 5, 25), -3_000, category: @salary)

    assert_equal 3_100, actuals.for(item).average
  end

  test "items without linked categories and lump sums have no actuals" do
    unlinked = @plan.items.create!(name: "Misc", kind: "expense", amount: 1, start_month: "2021-01")
    lump = @plan.items.create!(name: "Bonus", kind: "lump_sum", amount: 1, start_month: "2021-01")

    assert_nil actuals.for(unlinked)
    assert_nil actuals.for(lump)
  end

  test "excluded entries and transfers stay out" do
    item = expense_item
    spend(Date.new(2021, 5, 5), 1_000)
    excluded = spend(Date.new(2021, 5, 6), 500)
    excluded.update!(excluded: true)
    create_transaction(account: @account, date: Date.new(2021, 5, 7), amount: 700, category: @food, kind: "funds_movement")

    assert_equal 1_000, actuals.for(item).average
  end

  test "another member's private account stays out of the actuals" do
    item = expense_item
    private_account = Account.create!(family: @family, owner: users(:family_member), name: "Private", balance: 0,
                                      currency: "USD", accountable: Depository.new)
    spend(Date.new(2021, 5, 5), 1_000)
    create_transaction(account: private_account, date: Date.new(2021, 5, 6), amount: 4_000, category: @food, currency: "USD")

    admin = HousePlan::ItemActuals.new(@plan.reload, user: users(:family_admin), today: @today)
    member = HousePlan::ItemActuals.new(@plan.reload, user: users(:family_member), today: @today)

    assert_equal 1_000, admin.for(item).average
    assert_equal 4_000, member.for(item).average
  end

  test "accounts excluded from reports stay out" do
    item = expense_item
    spend(Date.new(2021, 5, 5), 1_000)
    @account.update!(exclude_from_reports: true)

    assert_nil actuals.for(item).average
  end
  test "shortfall is how far the real figure is behind plan" do
    expense = expense_item(amount: 800)
    spend(Date.new(2021, 5, 5), 1_000)
    income = @plan.items.create!(name: "Salary", kind: "income", amount: 3_000, start_month: "2021-01", categories: [ @salary ])
    spend(Date.new(2021, 5, 25), -2_500, category: @salary)

    actuals = actuals()

    assert_equal 200, actuals.shortfall(expense)
    assert_equal 500, actuals.shortfall(income)
    assert_equal 700, actuals.total_shortfall
  end

  test "an item running ahead of plan has a negative shortfall that does not count" do
    item = expense_item(amount: 2_000)
    spend(Date.new(2021, 5, 5), 1_000)

    actuals = actuals()

    assert_equal(-1_000, actuals.shortfall(item))
    assert_equal 0, actuals.total_shortfall
  end
end
