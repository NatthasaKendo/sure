require "test_helper"

class HousePlanScenariosControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @plan = HousePlan.for(users(:family_admin).family)
    @scenario = @plan.scenarios.create!(name: "A", purchase_month: "2028-02", house_price: 2_300_000, down_payment: 115_000,
                                        other_costs: 150_000, annual_rate: 6, years: 30, extra_monthly: 3_500)
  end

  test "new and edit render dialogs" do
    get new_house_plan_scenario_url
    assert_response :success

    get edit_house_plan_scenario_url(@scenario)
    assert_response :success
  end

  test "create adds a scenario" do
    assert_difference "@plan.scenarios.count", 1 do
      post house_plan_scenarios_url, params: { house_plan_scenario: {
        name: "B", purchase_month: "2030-01", house_price: "2500000", down_payment: "500000", other_costs: "150000",
        annual_rate: "5.75", years: "25", extra_monthly: "3500"
      } }
    end

    assert_redirected_to house_plan_url
    scenario = @plan.scenarios.find_by!(name: "B")
    assert_equal Date.new(2030, 1, 1), scenario.purchase_month
    assert_equal 5.75, scenario.annual_rate
  end

  test "create with invalid data re-renders" do
    assert_no_difference "@plan.scenarios.count" do
      post house_plan_scenarios_url, params: { house_plan_scenario: { name: "", purchase_month: "2030-01", house_price: "0" } }
    end

    assert_response :unprocessable_entity
  end

  test "an oversized price re-renders instead of raising" do
    post house_plan_scenarios_url, params: { house_plan_scenario: { name: "B", purchase_month: "2030-01", house_price: "1e20" } }

    assert_response :unprocessable_entity
  end
  test "update changes the scenario" do
    patch house_plan_scenario_url(@scenario), params: { house_plan_scenario: { house_price: "2100000" } }

    assert_redirected_to house_plan_url
    assert_equal 2_100_000, @scenario.reload.house_price
  end

  test "destroy removes the scenario" do
    assert_difference "@plan.scenarios.count", -1 do
      delete house_plan_scenario_url(@scenario)
    end
  end

  test "cannot reach another family's scenario" do
    foreign = HousePlan.for(families(:empty)).scenarios.create!(name: "Theirs", purchase_month: "2028-02", house_price: 1)

    delete house_plan_scenario_url(foreign)

    assert_response :not_found
    assert HousePlanScenario.exists?(foreign.id)
  end
end
