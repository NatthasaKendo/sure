require "test_helper"

class ThaiStatement::PdfExtractorTest < ActiveSupport::TestCase
  include ThaiStatementTestHelper

  test "groups items on the same line into one row, left to right" do
    items = [
      text_item("balance", 300, 100.5),
      text_item("date", 20, 100),
      text_item("next line", 20, 120)
    ]

    rows = ThaiStatement::PdfExtractor.group_rows(items)

    assert_equal [ [ "date", "balance" ], [ "next line" ] ], rows.map { |row| row.map(&:str) }
  end

  test "keeps items further apart than the tolerance on separate rows" do
    rows = ThaiStatement::PdfExtractor.group_rows([ text_item("a", 20, 100), text_item("b", 20, 103) ])

    assert_equal 2, rows.size
  end

  test "reads positioned text from a PDF in reading order" do
    pdf = build_pdf([
      [ 20, 700, "05-01-26" ], [ 200, 700, "10:15" ], [ 400, 700, "2,500.00" ],
      [ 20, 680, "06-01-26" ], [ 200, 680, "11:30" ], [ 400, 680, "150.00" ]
    ])

    rows = ThaiStatement::PdfExtractor.extract(pdf)

    assert_equal [ [ "05-01-26", "10:15", "2,500.00" ], [ "06-01-26", "11:30", "150.00" ] ], rows.map { |row| row.map(&:str) }
    assert_equal [ 20, 200, 400 ], rows.first.map { |item| item.x.round }
    assert rows.flatten.all? { |item| item.width.positive? }, "every item should have a measured width"
  end

  test "raises when the content is not a PDF" do
    assert_raises(ThaiStatement::UnreadablePdfError) { ThaiStatement::PdfExtractor.extract("not a pdf") }
  end

  private
    # A one-page PDF with the given [x, y, text] lines in Helvetica.
    def build_pdf(lines)
      stream = lines.map { |x, y, text| "BT /F1 10 Tf 1 0 0 1 #{x} #{y} Tm (#{text}) Tj ET" }.join("\n")
      objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
        "<< /Length #{stream.bytesize} >>\nstream\n#{stream}\nendstream",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
      ]

      pdf = +"%PDF-1.4\n"
      offsets = objects.each_with_index.map do |object, index|
        pdf.bytesize.tap { pdf << "#{index + 1} 0 obj\n#{object}\nendobj\n" }
      end

      xref_offset = pdf.bytesize
      pdf << "xref\n0 #{objects.size + 1}\n0000000000 65535 f \n"
      offsets.each { |offset| pdf << format("%010d 00000 n \n", offset) }
      pdf << "trailer\n<< /Size #{objects.size + 1} /Root 1 0 R >>\nstartxref\n#{xref_offset}\n%%EOF\n"
    end
end
