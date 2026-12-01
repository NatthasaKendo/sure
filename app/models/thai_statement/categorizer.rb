# Suggests one of the family's own categories for a statement line from
# keywords in its description (merchant names, in Thai and English). A
# suggestion is only ever a category that already exists, so importing never
# creates categories behind the user's back.
class ThaiStatement::Categorizer
  # What each keyword group stands for: whether it is money in or money out, the
  # names a family might already use for it, and the stock Sure categories
  # (keys under models.category.defaults) it falls under.
  SLOTS = {
    salary: { type: :income, names: [ "Salary" ], default_keys: %w[income] },
    other_income: { type: :income, names: [ "Other Income" ], default_keys: %w[income] },
    food_and_dining: { type: :expense, names: [ "Food & Dining" ], default_keys: %w[food_and_drink] },
    entertainment: { type: :expense, names: [ "Entertainment" ], default_keys: %w[entertainment] },
    transportation: { type: :expense, names: [ "Transportation" ], default_keys: %w[transportation] },
    healthcare: { type: :expense, names: [ "Healthcare" ], default_keys: %w[healthcare] },
    shopping: { type: :expense, names: [ "Shopping" ], default_keys: %w[shopping] },
    utilities: { type: :expense, names: [ "Utilities" ], default_keys: %w[utilities] },
    billing: { type: :expense, names: [ "Billing" ], default_keys: %w[utilities] },
    other: { type: :expense, names: [ "Other" ], default_keys: [] }
  }.freeze

  # Ordered; the first match wins.
  RULES = [
    # Income
    [ /เงินเดือน|salary|T\.C\.C/i, :salary ],
    [ /กรมสรรพา|tax\s*refund/i, :other_income ],

    # Food & dining
    [ /แมคโดนัลด์|mcdonald/i, :food_and_dining ],
    [ /ลัคกี้|ตี๋น้อย|สุกี้|ชาบู|subway|ซับเวย์|ชาตรามือ|sushi|ซูชิ|ทอดมัน|ทาโกะ|เคียวโฮ|บิงซู|กาแฟ|ร้านถุงเงิน|RESTAURANTS|พันธุ์ไทย|อีท\s*แอม\s*อา|MINOR\s*DQ|kong\s*cut/i, :food_and_dining ],
    [ /LINE\s*Pay\s*Merchant|LINE\s*PAY/i, :food_and_dining ],
    [ /ทิพย์ธารี|ฟู้ดทาโร่|ซูกิชิ|มิราเคิล|ปลูกผัก|MCP-Subway/i, :food_and_dining ],

    # Entertainment
    [ /สยาม\s*ซีนี|ซีนีเพล็กซ์|cinepl|cinema|major|SF\s*Cinema/i, :entertainment ],

    # Transportation
    [ /\bBTS\b|\bMRT\b|parking|PHA\b/i, :transportation ],

    # Healthcare
    [ /บู๊ทส์|boots\b|\bwatsons\b|วัตสัน/i, :healthcare ],

    # Shopping
    [ /DONKI|ดองกิ|โฮม\s*โปร|HomePro|HOME\s*PRO/i, :shopping ],
    [ /โลตัส|lotus|big\s*c|บิ๊กซี/i, :shopping ],

    # Utilities
    [ /ฟอร์ท\s*สมาร์ท|บุญเติม/i, :utilities ],

    # Billing
    [ /\bbilling\b|\binvoice\b|ใบแจ้งหนี้|bill\s*payment/i, :billing ],

    # Generic catch-alls, kept last
    [ /ไลน์\s*เพย์|true\s*money|truemoney|ทรู\s*มันน|วัด/i, :other ]
  ].freeze

  # The group a description belongs to, whatever the family's categories are.
  def self.slot_for(description)
    RULES.each do |pattern, slot|
      return slot if description.to_s.match?(pattern)
    end

    nil
  end

  def initialize(family)
    @family = family
  end

  # The name of an existing family category for +description+, or nil. A line
  # whose keyword group is for the other direction (a restaurant name on money
  # coming in) gets no suggestion rather than a wrong one.
  def suggest(description, type)
    slot = self.class.slot_for(description)
    return nil unless slot

    config = SLOTS.fetch(slot)
    return nil unless config[:type] == type.to_sym

    candidate_names(config).each do |name|
      existing = category_names[name.downcase]
      return existing if existing
    end

    nil
  end

  private
    attr_reader :family

    # Lowercased name => the name as the family wrote it.
    def category_names
      @category_names ||= family.categories.pluck(:name).index_by(&:downcase)
    end

    # The stock categories are named in the family's language, but a family may
    # have switched language since, or kept English ones.
    def candidate_names(config)
      localized = config[:default_keys].flat_map do |key|
        locales.filter_map do |locale|
          path = "models.category.defaults.#{key}"
          I18n.t(path, locale: locale) if I18n.exists?(path, locale: locale)
        end
      end

      (config[:names] + localized).uniq
    end

    def locales
      [ family.locale, :en, :th ].compact.map(&:to_sym).uniq & I18n.available_locales
    end
end
