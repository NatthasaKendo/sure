require "test_helper"

class HousePlanActualsAndTasksControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @plan = HousePlan.for(users(:family_admin).family)
  end

  test "entering a balance creates an actual for the month" do
    patch house_plan_actual_url(month: "2026-10"), params: { house_plan_actual: { balance: "123456.50" } }

    assert_redirected_to house_plan_url
    assert_equal 123_456.5, @plan.actuals.find_by!(month: "2026-10").balance
  end

  test "entering a balance again replaces it" do
    @plan.actuals.create!(month: "2026-10", balance: 1)

    assert_no_difference "@plan.actuals.count" do
      patch house_plan_actual_url(month: "2026-10"), params: { house_plan_actual: { balance: "2" } }
    end

    assert_equal 2, @plan.actuals.find_by!(month: "2026-10").balance
  end

  test "clearing the balance removes the override" do
    @plan.actuals.create!(month: "2026-10", balance: 1)

    patch house_plan_actual_url(month: "2026-10"), params: { house_plan_actual: { balance: "" } }

    assert_empty @plan.actuals.reload
  end

  test "destroy removes the override" do
    @plan.actuals.create!(month: "2026-10", balance: 1)

    delete house_plan_actual_url(month: "2026-10")

    assert_empty @plan.actuals.reload
  end

  test "a malformed month is not found" do
    patch house_plan_actual_url(month: "soon"), params: { house_plan_actual: { balance: "1" } }

    assert_response :not_found
  end

  test "tasks can be added, ticked and removed" do
    assert_difference "@plan.tasks.count", 1 do
      post house_plan_tasks_url, params: { house_plan_task: { title: "Check the fee measure" } }
    end
    task = @plan.tasks.find_by!(title: "Check the fee measure")

    patch house_plan_task_url(task), params: { house_plan_task: { done: "true" } }
    assert task.reload.done

    patch house_plan_task_url(task), params: { house_plan_task: { done: "false" } }
    assert_not task.reload.done

    assert_difference "@plan.tasks.count", -1 do
      delete house_plan_task_url(task)
    end
  end

  test "ticking a task without a value unticks it instead of raising" do
    task = @plan.tasks.create!(title: "Done already", done: true)

    patch house_plan_task_url(task), params: { house_plan_task: { done: "" } }

    assert_redirected_to house_plan_url
    assert_not task.reload.done
  end

  test "an oversized balance is refused with a message" do
    patch house_plan_actual_url(month: "2026-10"), params: { house_plan_actual: { balance: "1e20" } }

    assert_redirected_to house_plan_url
    assert_empty @plan.actuals.reload
  end
  test "a blank task is refused" do
    assert_no_difference "@plan.tasks.count" do
      post house_plan_tasks_url, params: { house_plan_task: { title: "" } }
    end

    assert_redirected_to house_plan_url
  end
end
