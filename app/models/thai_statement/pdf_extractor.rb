# Pulls positioned text out of a PDF and groups it into visual rows, which is
# what the bank parsers read amounts and dates from.
class ThaiStatement::PdfExtractor
  # +y+ is a reading-order rank: smaller is earlier, across pages as well.
  Item = Struct.new(:str, :x, :y, :width, :page, keyword_init: true)

  # Larger than any page height, so a later page always ranks after an earlier one.
  PAGE_STRIDE = 100_000.0
  ROW_TOLERANCE = 2.0

  def self.extract(content)
    new(content).extract
  end

  def self.group_rows(items, tolerance: ROW_TOLERANCE)
    rows = []
    current = []
    base_y = nil

    items.sort_by.with_index { |item, index| [ item.y, item.x, index ] }.each do |item|
      if base_y.nil? || (item.y - base_y).abs <= tolerance
        current << item
        base_y ||= item.y
      else
        rows << sort_by_x(current)
        current = [ item ]
        base_y = item.y
      end
    end

    rows << sort_by_x(current) if current.any?
    rows
  end

  def self.sort_by_x(items)
    items.sort_by.with_index { |item, index| [ item.x, index ] }
  end

  def initialize(content)
    @content = content
  end

  # Rows of items, each row ordered left to right.
  def extract
    self.class.group_rows(items)
  end

  private
    attr_reader :content

    def items
      reader = PDF::Reader.new(StringIO.new(content.to_s))

      reader.pages.each_with_index.flat_map do |page, index|
        page.runs.filter_map do |run|
          next if run.text.to_s.strip.empty?

          Item.new(str: run.text, x: run.x.to_f, y: (index * PAGE_STRIDE) - run.y.to_f, width: run.width.to_f, page: index + 1)
        end
      end
    rescue PDF::Reader::EncryptedPDFError
      # Password-protected statements are not supported: there is nowhere to
      # enter the password.
      raise ThaiStatement::EncryptedPdfError
    rescue StandardError => e
      Rails.logger.warn("ThaiStatement: could not read PDF (#{e.class})")
      raise ThaiStatement::UnreadablePdfError
    end
end
