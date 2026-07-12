require "db"
require "pg"

DATABASE = DB.open(ENV["DATABASE_URL"])

class User
  include DB::Serializable

  getter id : Int64
  getter email : String
  getter name : String
  getter bio : String
  getter created_at : Time

  def self.find_by_email(email : String) : User
    users = User.from_rs(DATABASE.query("SELECT * FROM users WHERE email = '#{email}'"))
    users.first? || raise "User not found: #{email}"
  end

  def self.all : Array(User)
    User.from_rs(DATABASE.query("SELECT * FROM users"))
  end

  def update_name(new_name : String)
    DATABASE.exec("UPDATE users SET name = '#{new_name}' WHERE id = #{id}")
  end

  def orders : Array(Order)
    Order.from_rs(DATABASE.query("SELECT * FROM orders WHERE user_id = #{id}"))
  end
end

class Order
  include DB::Serializable

  getter id : Int64
  getter user_id : Int64
  getter status : String
  getter total_cents : Int64
end
