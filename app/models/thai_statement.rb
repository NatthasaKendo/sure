# Reads Thai bank statement PDFs (Kasikorn "K PLUS" and Krungthai) into
# transactions. The statements are tables whose debit, credit and balance
# columns are only told apart by where each amount sits on the page, so parsing
# works on text items with coordinates rather than on plain extracted text.
module ThaiStatement
  KRUNGTHAI_PATTERN = /ธนาคารกรุงไทย|Krungthai|กรุงไทย/i
  KASIKORN_PATTERN = /กสิกรไทย|KASIKORN|K\s*PLUS|ธนาคารกสิกร/i

  ParsedTransaction = Data.define(:date, :amount, :type, :description, :raw_line)
  Result = Data.define(:bank, :transactions, :warnings)

  # A parser warning is a translation key plus its values; #message resolves it.
  ParseWarning = Data.define(:key, :params) do
    def initialize(key:, params: {})
      super
    end

    def message
      I18n.t("thai_statement_import.warnings.#{key}", **params)
    end
  end

  class Error < StandardError
    def i18n_key
      self.class.name.demodulize.underscore.delete_suffix("_error")
    end
  end

  class EncryptedPdfError < Error; end
  class UnreadablePdfError < Error; end
  class UnsupportedBankError < Error; end
  class NoTransactionsError < Error; end
  class CurrencyMismatchError < Error; end

  class << self
    def parse(pdf_content)
      parse_rows(PdfExtractor.extract(pdf_content))
    end

    def parse_rows(rows)
      case detect_bank(rows_text(rows))
      when :krungthai then KrungthaiParser.parse(rows)
      when :kasikorn then KasikornParser.parse(rows)
      else
        Result.new(bank: :unknown, transactions: [], warnings: [ ParseWarning.new(key: :unsupported_bank) ])
      end
    end

    # A statement can name the other bank (a transfer to a Krungthai account on
    # a Kasikorn statement), so when both match, the one named first wins: the
    # statement's own header comes before any transaction line.
    def detect_bank(text)
      found = {
        krungthai: text =~ KRUNGTHAI_PATTERN,
        kasikorn: text =~ KASIKORN_PATTERN
      }.compact

      found.min_by { |_bank, position| position }&.first || :unknown
    end

    def rows_text(rows)
      rows.map { |row| row.map(&:str).join(" ") }.join("\n")
    end
  end
end
