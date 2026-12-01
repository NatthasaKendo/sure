require "test_helper"

class HousePlanItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @plan = HousePlan.for(users(:family_admin).family)
    @item = @plan.items.create!(name: "Food", kind: "expense", amount: 800, start_month: "2026-10",
                                categories: [ categories(:food_and_drink) ])
  end

  test "new and edit render dialogs" do
    get new_house_plan_item_url
    assert_response :success

    get edit_house_plan_item_url(@item)
    assert_response :success
    assert_select "input[type=checkbox][value='#{categories(:food_and_drink).id}'][checked]"
  end

  test "create adds an item with linked categories" do
    assert_difference "@plan.items.count", 1 do
      post house_plan_items_url, params: { house_plan_item: {
        name: "Salary", kind: "income", amount: "43000", start_month: "2026-10", end_month: "", notes: "Net",
        category_ids: [ "", categories(:income).id ]
      } }
    end

    item = @plan.items.find_by!(name: "Salary")
    assert_redirected_to house_plan_url
    assert_equal Date.new(2026, 10, 1), item.start_month
    assert_nil item.end_month
    assert_equal [ categories(:income).id ], item.category_ids
  end

  test "create ignores categories from another family" do
    other = Category.create!(name: "Elsewhere", family: families(:empty))

    post house_plan_items_url, params: { house_plan_item: {
      name: "Salary", kind: "income", amount: "1", start_month: "2026-10", category_ids: [ other.id ]
    } }

    assert_empty @plan.items.find_by!(name: "Salary").category_ids
  end

  test "a lump sum drops its end month and categories" do
    post house_plan_items_url, params: { house_plan_item: {
      name: "Bonus", kind: "lump_sum", amount: "10", start_month: "2027-02", end_month: "2027-05",
      category_ids: [ categories(:income).id ]
    } }

    item = @plan.items.find_by!(name: "Bonus")
    assert_nil item.end_month
    assert_empty item.category_ids
  end

  test "create with invalid data re-renders" do
    assert_no_difference "@plan.items.count" do
      post house_plan_items_url, params: { house_plan_item: { name: "", kind: "expense", amount: "1", start_month: "2026-10" } }
    end

    assert_response :unprocessable_entity
  end

  test "an unknown kind or oversized amount re-renders instead of raising" do
    post house_plan_items_url, params: { house_plan_item: { name: "X", kind: "bogus", amount: "1", start_month: "2026-10" } }
    assert_response :unprocessable_entity

    post house_plan_items_url, params: { house_plan_item: { name: "X", kind: "expense", amount: "1e20", start_month: "2026-10" } }
    assert_response :unprocessable_entity
  end
  test "update changes only the amount and keeps the categories when they are not sent" do
    patch house_plan_item_url(@item), params: { house_plan_item: { amount: "1250" } }

    assert_redirected_to house_plan_url
    assert_equal 1_250, @item.reload.amount
    assert_equal [ categories(:food_and_drink).id ], @item.category_ids
  end

  test "destroy removes the item" do
    assert_difference "@plan.items.count", -1 do
      delete house_plan_item_url(@item)
    end

    assert_redirected_to house_plan_url
  end

  test "cannot reach another family's item" do
    other_plan = HousePlan.for(families(:empty))
    foreign = other_plan.items.create!(name: "Theirs", kind: "expense", amount: 1, start_month: "2026-10")

    patch house_plan_item_url(foreign), params: { house_plan_item: { amount: "9" } }

    assert_response :not_found
    assert_equal 1, foreign.reload.amount
  end

  test "guests cannot change items" do
    sign_in family_guest

    assert_no_difference "@plan.items.count" do
      delete house_plan_item_url(@item)
    end
  end
end
