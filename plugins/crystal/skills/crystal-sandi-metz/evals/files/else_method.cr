class SubscriptionManager
  def compute_price(user : User, plan : String, coupon : String?, annual : Bool) : Float64
    if plan == "starter"
      base = 9.90
    elsif plan == "pro"
      base = 29.90
    elsif plan == "enterprise"
      base = 99.90
    else
      raise "Unknown plan: #{plan}"
    end

    if annual
      total = base * 10  # 2 months free
    else
      total = base
    end

    if coupon
      if coupon == "WELCOME10"
        total = total * 0.90
      elsif coupon == "STUDENT50"
        if user.verified_student?
          total = total * 0.50
        else
          # coupon invalid for non-students, ignore
          total = total
        end
      elsif coupon.starts_with?("PROMO")
        discount = coupon[5..].to_f? || 0.0
        if discount > 0 && discount <= 50
          total = total * (1 - discount / 100)
        else
          total = total
        end
      else
        # unknown coupon, ignore
        total = total
      end
    else
      total = total
    end

    if user.tax_exempt?
      total
    else
      total * 1.20  # TVA 20%
    end
  end
end
