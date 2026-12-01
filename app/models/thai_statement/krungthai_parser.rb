# Krungthai (KTB) statements: dates as dd/mm/yy in the Buddhist calendar.
class ThaiStatement::KrungthaiParser < ThaiStatement::BankParser
  DATE_PATTERN = %r{\A(\d{2})/(\d{2})/(\d{2})\z}

  KEYWORD_TYPES = [
    [ /เงินเดือน|BSD02|T\.C\.C/i, :income, "เงินเดือน (Salary)" ],
    [ /รับโอน|รับเงิน/, :income, "รับโอนเงิน" ],
    [ /โอนเงินออก-?พร้อมเพย์|MORISW/i, :expense, "โอนพร้อมเพย์ (PromptPay)" ],
    [ /โอนเงินออก|IORSWT/i, :expense, "โอนเงินออก (Transfer Out)" ],
    [ /ถอนเงินสด/, :expense, "ถอนเงินสด (Cash Withdrawal)" ],
    [ /ชำระ/, :expense, "ชำระเงิน (Payment)" ]
  ].freeze

  EMPLOYER_PATTERN = /T\.C\.C\.TECHNOLO|ที\.ซี\.ซี\.\s*เทคโนโลยี/i
  MSISDN_PATTERN = /MSISDN\s*(\d{8,})/
  REFERENCE_PATTERN = /(\d{3}-\d{6,})/

  private
    def bank = :krungthai

    def bank_name = "Krungthai"

    def date_pattern = DATE_PATTERN

    def keyword_types = KEYWORD_TYPES

    # A two-digit Buddhist year: "69" is 2569 BE, which is 2026.
    def calendar_year(two_digit_year)
      2500 + two_digit_year - 543
    end

    def build_description(text, label)
      if text.match?(EMPLOYER_PATTERN)
        "#{label} - T.C.C. Technology"
      elsif (msisdn = text.match(MSISDN_PATTERN))
        "#{label} - #{msisdn[1]}"
      elsif (reference = text.match(REFERENCE_PATTERN))
        "#{label} - #{reference[1]}"
      else
        label
      end
    end
end
