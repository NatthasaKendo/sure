# What a loan at a given rate and term means for the household: the payment, its
# share of net income, and the largest loans the comfort level and the banks'
# debt-service ratio allow.
class HousePlan::Affordability
  attr_reader :plan, :annual_rate, :years, :price, :down_payment

  def initialize(plan, annual_rate:, years:, price: 0, down_payment: 0)
    @plan = plan
    @annual_rate = annual_rate.to_d
    @years = years.to_i
    @price = price.to_d
    @down_payment = down_payment.to_d
  end

  def loan
    [ price - down_payment, 0 ].max
  end

  def payment
    HousePlan::Mortgage.payment(loan, annual_rate, years)
  end

  def payment_pct_of_net
    plan.net_income.positive? ? payment / plan.net_income * 100 : 0.to_d
  end

  def payment_per_million
    HousePlan::Mortgage.payment(1_000_000, annual_rate, years)
  end

  def comfort_loan
    max_loan(plan.comfort_payment)
  end

  def bank_min_loan
    max_loan(plan.bank_min_payment)
  end

  def bank_max_loan
    max_loan(plan.bank_max_payment)
  end

  private
    def max_loan(monthly_payment)
      HousePlan::Mortgage.max_loan(monthly_payment, annual_rate, years)
    end
end
