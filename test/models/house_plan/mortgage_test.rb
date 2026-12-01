require "test_helper"

class HousePlan::MortgageTest < ActiveSupport::TestCase
  test "payment on a 1M loan at 6% over 30 years" do
    assert_in_delta 5995.51, HousePlan::Mortgage.payment(1_000_000, 6, 30), 0.01
  end

  test "payment scales with the principal" do
    assert_in_delta 2 * HousePlan::Mortgage.payment(1_000_000, 6, 30), HousePlan::Mortgage.payment(2_000_000, 6, 30), 0.001
  end

  test "payment at a zero rate is the principal spread over the months" do
    assert_in_delta 8333.33, HousePlan::Mortgage.payment(1_000_000, 0, 10), 0.01
  end

  test "payment is zero without a principal or a term" do
    assert_equal 0, HousePlan::Mortgage.payment(0, 6, 30)
    assert_equal 0, HousePlan::Mortgage.payment(-5, 6, 30)
    assert_equal 0, HousePlan::Mortgage.payment(1_000_000, 6, 0)
  end

  test "max loan is the present value of the payments" do
    assert_in_delta 166.7916, HousePlan::Mortgage.max_loan(1, 6, 30), 0.0001
  end

  test "max loan at a zero rate is payment times months" do
    assert_equal 1_200_000, HousePlan::Mortgage.max_loan(10_000, 0, 10)
  end

  test "max loan and payment are inverses" do
    loan = HousePlan::Mortgage.max_loan(12_900, 6.25, 25)

    assert_in_delta 12_900, HousePlan::Mortgage.payment(loan, 6.25, 25), 0.001
  end

  test "max loan is zero without a payment or a term" do
    assert_equal 0, HousePlan::Mortgage.max_loan(0, 6, 30)
    assert_equal 0, HousePlan::Mortgage.max_loan(10_000, 6, 0)
  end
end
