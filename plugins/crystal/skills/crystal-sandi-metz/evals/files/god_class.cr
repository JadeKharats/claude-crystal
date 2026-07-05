class ReportService
  def initialize
    @db = DB.open("postgres://localhost/myapp")
    @mailer = SMTPMailer.new("smtp.company.fr", 587)
    @cache = MemoryCache.new
  end

  def generate_and_send(user_id : Int64, report_type : String, format : String,
                        start_date : Time, end_date : Time, include_drafts : Bool,
                        recipient_email : String)
    user = @db.query_one("SELECT * FROM users WHERE id = $1", user_id, as: {id: Int64, name: String, email: String})

    if report_type == "sales"
      rows = @db.query_all("SELECT * FROM orders WHERE created_at BETWEEN $1 AND $2", start_date, end_date, as: {id: Int64, total: Float64, status: String})
      if include_drafts
        draft_rows = @db.query_all("SELECT * FROM draft_orders WHERE created_at BETWEEN $1 AND $2", start_date, end_date, as: {id: Int64, total: Float64, status: String})
        rows = rows + draft_rows
      end
      total = 0.0
      rows.each do |row|
        if row[:status] == "completed"
          total += row[:total]
        elsif row[:status] == "refunded"
          total -= row[:total]
        else
          # pending, skip
        end
      end
      if format == "csv"
        content = "id,total,status\n"
        rows.each do |row|
          content += "#{row[:id]},#{row[:total]},#{row[:status]}\n"
        end
      elsif format == "json"
        content = "[" + rows.map { |r| "{\"id\":#{r[:id]},\"total\":#{r[:total]}}" }.join(",") + "]"
      else
        content = rows.map { |r| "#{r[:id]}: #{r[:total]}" }.join("\n")
      end
    elsif report_type == "users"
      rows = @db.query_all("SELECT * FROM users WHERE created_at BETWEEN $1 AND $2", start_date, end_date, as: {id: Int64, name: String, email: String})
      total = rows.size.to_f
      if format == "csv"
        content = "id,name,email\n"
        rows.each { |r| content += "#{r[:id]},#{r[:name]},#{r[:email]}\n" }
      elsif format == "json"
        content = "[" + rows.map { |r| "{\"id\":#{r[:id]},\"name\":\"#{r[:name]}\"}" }.join(",") + "]"
      else
        content = rows.map { |r| "#{r[:id]}: #{r[:name]}" }.join("\n")
      end
    else
      raise "Unknown report type: #{report_type}"
    end

    cache_key = "report_#{user_id}_#{report_type}_#{start_date.to_s}_#{end_date.to_s}"
    @cache.set(cache_key, content, ttl: 3600)

    subject = "Your #{report_type} report"
    body = "Hi #{user[:name]},\n\nPlease find attached your report.\n\nTotal: #{total}\n\nRegards"
    @mailer.send(
      from: "reports@company.fr",
      to: recipient_email,
      subject: subject,
      body: body,
      attachment: content,
      attachment_name: "report.#{format}"
    )

    @db.exec("INSERT INTO report_logs (user_id, report_type, generated_at) VALUES ($1, $2, $3)",
             user_id, report_type, Time.utc)
    true
  end

  def list_reports(user_id : Int64) : Array(String)
    @db.query_all("SELECT report_type FROM report_logs WHERE user_id = $1 ORDER BY generated_at DESC LIMIT 20",
                  user_id, as: String)
  end

  def clear_cache(user_id : Int64, report_type : String, start_date : Time, end_date : Time)
    key = "report_#{user_id}_#{report_type}_#{start_date.to_s}_#{end_date.to_s}"
    @cache.delete(key)
  end
end
