require "test_helper"

class HousePlansControllerTest < ActionDispatch::IntegrationTest
  include BalanceTestHelper
  setup do
    @user = users(:family_admin)
    @family = @user.family
    sign_in @user
    ensure_tailwind_build
    @plan = HousePlan.for(@family)
    @plan.update!(start_month: Date.current.beginning_of_month << 1, starting_cash: 10_000, net_income: 40_000, gross_income: 45_000)
    @plan.items.create!(name: "Salary", kind: "income", amount: 40_000, start_month: @plan.start_month)
    @plan.scenarios.create!(name: "Scenario A", purchase_month: Date.current.beginning_of_month >> 6, house_price: 2_000_000,
                            down_payment: 200_000, other_costs: 100_000, annual_rate: 6, years: 30, extra_monthly: 3_000)
    @plan.tasks.create!(title: "Open a savings account")
  end

  test "show renders the plan" do
    get house_plan_url

    assert_response :success
    assert_select "h1", I18n.t("house_plans.show.title")
    assert_select "h3", "Scenario A"
    assert_match "Salary", response.body
    assert_match "Open a savings account", response.body
  end

  test "show renders in Thai with the Buddhist year" do
    @family.update!(locale: "th")

    get house_plan_url

    assert_response :success
    assert_match "#{Date.current.beginning_of_month.year + 543}", response.body
  end

  test "show seeds a plan for a family that has none" do
    @plan.destroy!

    assert_difference "HousePlan.count", 1 do
      get house_plan_url
    end

    assert_response :success
  end

  test "the calculator reads its figures from the URL" do
    get house_plan_url(calc: { rate: "4", years: "20", price: "3000000", down: "1000000" })

    assert_response :success
    assert_select "input[name='calc[rate]'][value='4']"
    assert_select "input[name='calc[price]'][value='3000000']"
  end

  test "edit renders the settings dialog with only accessible asset accounts" do
    get edit_house_plan_url

    assert_response :success
    assert_select "input[type=checkbox][value='#{accounts(:depository).id}']"
    assert_select "input[type=checkbox][value='#{accounts(:credit_card).id}']", count: 0
  end

  test "update saves settings and linked accounts" do
    patch house_plan_url, params: { house_plan: {
      start_month: "2026-10", starting_cash: "5000", gross_income: "50000", net_income: "45000", comfort_pct: "35",
      bank_dsr_min_pct: "40", bank_dsr_max_pct: "50", emergency_months: "4", living_expense: "12000",
      gov_measure_end: "2027-06", horizon_months: "48", savings_account_ids: [ "", accounts(:depository).id ]
    } }

    assert_redirected_to house_plan_url
    @plan.reload
    assert_equal Date.new(2026, 10, 1), @plan.start_month
    assert_equal 48, @plan.horizon_months
    assert_equal [ accounts(:depository).id ], @plan.savings_account_ids
  end

  test "update ignores accounts the user cannot link" do
    patch house_plan_url, params: { house_plan: { horizon_months: "12", savings_account_ids: [ accounts(:credit_card).id ] } }

    assert_redirected_to house_plan_url
    assert_empty @plan.reload.savings_account_ids
  end

  test "update with invalid settings re-renders the form and keeps the account links" do
    @plan.update!(savings_account_ids: [ accounts(:depository).id ])

    patch house_plan_url, params: { house_plan: { horizon_months: "0", savings_account_ids: [ "" ] } }

    assert_response :unprocessable_entity
    assert_equal [ accounts(:depository).id ], @plan.reload.savings_account_ids
  end

  test "update responds to turbo with a redirect action" do
    patch house_plan_url, params: { house_plan: { horizon_months: "36" } }, headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :success
    assert_match "redirect", response.body
    assert_equal 36, @plan.reload.horizon_months
  end

  test "show leaves another member's private account balance out" do
    private_fund = Account.create!(family: @family, owner: users(:family_member), name: "Hidden fund", balance: 0,
                                   currency: "USD", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ private_fund.id ])
    create_balance(account: private_fund, date: Date.current, balance: 987_654)

    get house_plan_url
    assert_response :success
    assert_no_match "987,654", response.body

    sign_in users(:family_member)
    get house_plan_url
    assert_match "987,654", response.body
  end

  test "saving settings keeps links to accounts the user cannot see" do
    private_fund = Account.create!(family: @family, owner: users(:family_member), name: "Hidden fund", balance: 0,
                                   currency: "USD", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ private_fund.id, accounts(:depository).id ])

    patch house_plan_url, params: { house_plan: { horizon_months: "24", savings_account_ids: [ "" ] } }

    assert_redirected_to house_plan_url
    assert_equal [ private_fund.id ], @plan.reload.savings_account_ids
  end

  test "saving settings adds newly ticked accounts next to hidden links" do
    private_fund = Account.create!(family: @family, owner: users(:family_member), name: "Hidden fund", balance: 0,
                                   currency: "USD", accountable: Depository.new)
    @plan.update!(savings_account_ids: [ private_fund.id ])

    patch house_plan_url, params: { house_plan: { horizon_months: "24", savings_account_ids: [ "", accounts(:depository).id ] } }

    assert_equal [ private_fund.id, accounts(:depository).id ].sort, @plan.reload.savings_account_ids.sort
  end

  test "calculator figures are clamped so a huge term cannot stall the page" do
    get house_plan_url(calc: { rate: "1000000", years: "100000000", price: "-5", down: "abc" })

    assert_response :success
    assert_select "input[name='calc[years]'][value='50']"
    assert_select "input[name='calc[rate]'][value='100']"
    assert_select "input[name='calc[price]'][value='0']"
    assert_select "input[name='calc[down]'][value='0']"
  end

  test "calculator rate is rounded and non-finite figures fall back to the minimum" do
    get house_plan_url(calc: { rate: "6.#{'1' * 5000}", years: "NaN", price: "Infinity" })

    assert_response :success
    assert_select "input[name='calc[rate]'][value='6.1111']"
    assert_select "input[name='calc[years]'][value='1']"
  end

  test "an oversized setting is refused, not a server error" do
    patch house_plan_url, params: { house_plan: { starting_cash: "1e20" } }

    assert_response :unprocessable_entity
  end
  test "guests can look but not change" do
    sign_in family_guest

    get house_plan_url
    assert_response :success

    patch house_plan_url, params: { house_plan: { horizon_months: "12" } }
    assert_redirected_to accounts_url
    assert_not_equal 12, @plan.reload.horizon_months
  end

  test "requires sign in" do
    reset!

    get house_plan_url

    assert_redirected_to new_session_url
  end
end
