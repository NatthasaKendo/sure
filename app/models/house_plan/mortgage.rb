# Fixed-rate annuity maths. Rates are annual percentages (6 means 6%).
module HousePlan::Mortgage
  module_function

  # Monthly payment that repays `principal` over `years`.
  def payment(principal, annual_rate_pct, years)
    principal = principal.to_d
    months = years.to_i * 12
    return 0.to_d if principal <= 0 || months <= 0

    rate = monthly_rate(annual_rate_pct)
    return principal / months if rate.zero?

    principal * rate / (1 - discount(rate, months))
  end

  # Largest loan a given monthly payment can service.
  def max_loan(payment, annual_rate_pct, years)
    payment = payment.to_d
    months = years.to_i * 12
    return 0.to_d if payment <= 0 || months <= 0

    rate = monthly_rate(annual_rate_pct)
    return payment * months if rate.zero?

    payment * (1 - discount(rate, months)) / rate
  end

  def monthly_rate(annual_rate_pct)
    annual_rate_pct.to_d / 100 / 12
  end

  # (1 + rate)^-months
  def discount(rate, months)
    1 / ((1 + rate)**months)
  end
end
