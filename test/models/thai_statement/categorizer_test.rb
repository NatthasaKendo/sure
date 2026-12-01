require "test_helper"

class ThaiStatement::CategorizerTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
  end

  test "groups descriptions by keyword, in Thai and English" do
    {
      "เงินเดือน (Salary) - T.C.C. Technology" => :salary,
      "รับโอนเงิน - กรมสรรพากร" => :other_income,
      "บัตรเดบิต (Card) - แมคโดนัลด์ สาขา" => :food_and_dining,
      "McDonald's Siam" => :food_and_dining,
      "ชำระเงิน - LINE PAY" => :food_and_dining,
      "Major Cineplex" => :entertainment,
      "BTS Skytrain top-up" => :transportation,
      "Watsons" => :healthcare,
      "โลตัส สุขุมวิท" => :shopping,
      "ชำระเงิน - บุญเติม" => :utilities,
      "Bill Payment" => :billing,
      "True Money wallet" => :other
    }.each do |description, slot|
      assert_equal slot, ThaiStatement::Categorizer.slot_for(description), description
    end
  end

  test "has no group for an unrecognized description" do
    assert_nil ThaiStatement::Categorizer.slot_for("โอนเงิน (Transfer) - สมชาย")
  end

  test "the first matching keyword group wins" do
    assert_equal :food_and_dining, ThaiStatement::Categorizer.slot_for("Subway at Major Cineplex")
  end

  test "suggests the family's own category for the group" do
    categorizer = ThaiStatement::Categorizer.new(@family)

    assert_equal "Food & Drink", categorizer.suggest("บัตรเดบิต (Card) - แมคโดนัลด์", :expense)
    assert_equal "Income", categorizer.suggest("เงินเดือน (Salary) - T.C.C. Technology", :income)
  end

  test "prefers the name the statement feature was built around" do
    @family.categories.create!(name: "Food & Dining", color: "#f97316", lucide_icon: "utensils")

    assert_equal "Food & Dining", ThaiStatement::Categorizer.new(@family).suggest("McDonald's", :expense)
  end

  test "matches the category name regardless of case and returns it as the family wrote it" do
    @family.categories.create!(name: "SHOPPING", color: "#3b82f6", lucide_icon: "shopping-cart")

    assert_equal "SHOPPING", ThaiStatement::Categorizer.new(@family).suggest("Big C", :expense)
  end

  test "suggests nothing when the family has no category for the group" do
    assert_nil ThaiStatement::Categorizer.new(@family).suggest("BTS", :expense)
  end

  test "suggests nothing when the keyword group is for the other direction" do
    assert_nil ThaiStatement::Categorizer.new(@family).suggest("McDonald's", :income)
    assert_nil ThaiStatement::Categorizer.new(@family).suggest("เงินเดือน", :expense)
  end

  test "suggests nothing for an unrecognized description" do
    assert_nil ThaiStatement::Categorizer.new(@family).suggest("โอนเงิน (Transfer) - สมชาย", :expense)
  end
end
