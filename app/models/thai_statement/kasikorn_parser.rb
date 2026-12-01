# Kasikorn (KBank) statements: dates as dd-mm-yy in the Gregorian calendar.
class ThaiStatement::KasikornParser < ThaiStatement::BankParser
  DATE_PATTERN = /\A(\d{2})-(\d{2})-(\d{2})\z/

  KEYWORD_TYPES = [
    [ /รับโอนเงินอัตโนมัติ/, :income, "รับโอนเงินอัตโนมัติ" ],
    [ /รับโอนเงินผ่าน\s*QR/, :income, "รับโอนผ่าน QR" ],
    [ /รับโอนเงิน/, :income, "รับโอนเงิน" ],
    [ /รับเงิน/, :income, "รับเงิน" ],
    [ /ถอนเงินสด/, :expense, "ถอนเงินสด (ATM)" ],
    [ /ชำระด้วยบัตรเดบิต|เครื่องรูดบัตร/, :expense, "บัตรเดบิต (Card)" ],
    [ /ชำระเงิน/, :expense, "ชำระเงิน (Payment)" ],
    [ /โอนเงิน/, :expense, "โอนเงิน (Transfer)" ]
  ].freeze

  MERCHANT_PATTERN = /เพื่อชำระ\s*Ref\s*\S+\s*([^(\n]{2,80})/
  COUNTERPARTY_PATTERN = /(?:จาก|โอนไป)(?:\s+พร้อมเพย์)?(?:\s+[A-Z]{2,5})?\s+X?\d+\s+([^\d\n][^\n]{1,79})/
  REFERENCE_PATTERN = /รหัสอ้างอิง\s*([A-Z0-9]+)/
  CARRIED_FORWARD_PATTERN = /ยอดยกมา\s+(\d{1,3}(?:,\d{3})*\.\d{2})/

  private
    def bank = :kasikorn

    def bank_name = "Kasikorn"

    def date_pattern = DATE_PATTERN

    def keyword_types = KEYWORD_TYPES

    def calendar_year(two_digit_year)
      2000 + two_digit_year
    end

    # "ยอดยกมา" (balance brought forward) opens the table.
    def opening_balance(table_rows)
      table_rows.each do |row|
        match = row_text(row).match(CARRIED_FORWARD_PATTERN)
        return parse_amount(match[1]) if match
      end

      nil
    end

    def build_description(text, label)
      if (merchant = text.match(MERCHANT_PATTERN))
        "#{label} - #{merchant[1].strip}"
      elsif (counterparty = text.match(COUNTERPARTY_PATTERN))
        "#{label} - #{counterparty[1].strip}"
      elsif (reference = text.match(REFERENCE_PATTERN))
        "#{label} - #{reference[1]}"
      else
        label
      end
    end
end
