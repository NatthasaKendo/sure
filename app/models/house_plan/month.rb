# Plan months are dates pinned to the first day of the month. Forms and URLs
# carry them as "YYYY-MM"; labels follow the active locale.
module HousePlan::Month
  FORMAT = /\A(\d{4})-(\d{2})\z/

  module_function

  def parse(value)
    case value
    when nil, "" then nil
    when Date, Time, DateTime then value.to_date.beginning_of_month
    when String
      if (match = FORMAT.match(value.strip))
        Date.new(match[1].to_i, match[2].to_i, 1)
      else
        Date.iso8601(value).beginning_of_month
      end
    else
      value.to_date.beginning_of_month
    end
  rescue Date::Error, RangeError
    nil
  end

  def add(month, count)
    month.beginning_of_month >> count
  end

  def between(from, to)
    (to.year - from.year) * 12 + (to.month - from.month)
  end

  # Value for an <input type="month"> and for URL params.
  def param(month)
    month&.strftime("%Y-%m")
  end

  # "Oct 2026" in English, "ต.ค. 2569" in Thai: Thai uses the Buddhist era,
  # which the locale declares through house_plans.year_offset.
  def label(month, locale: I18n.locale)
    return nil if month.nil?

    I18n.with_locale(locale) do
      names = I18n.t("date.abbr_month_names")
      offset = I18n.t("house_plans.year_offset", default: 0).to_i
      I18n.t("house_plans.month_label", month: names[month.month], year: month.year + offset)
    end
  end
end
