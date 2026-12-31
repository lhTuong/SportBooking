package com.sportbook.controller;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.client.j2se.MatrixToImageWriter;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import com.sportbook.entity.Booking;
import com.sportbook.entity.Payment;
import com.sportbook.repository.BookingRepository;
import com.sportbook.repository.PaymentRepository;
import com.sportbook.service.MomoService;
import jakarta.servlet.http.HttpServletRequest;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.web.bind.annotation.*;

import java.io.ByteArrayOutputStream;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.text.NumberFormat;
import java.time.LocalDateTime;
import java.util.*;

@RestController
@RequestMapping("/api/Payments")
@RequiredArgsConstructor
@Slf4j
public class PaymentController {

    private final MomoService momoService;
    private final BookingRepository bookingRepository;
    private final PaymentRepository paymentRepository;
    private final SimpMessagingTemplate messagingTemplate;

    @PostMapping("/create-url/{bookingId}")
    public ResponseEntity<?> createPaymentUrl(
            @PathVariable Integer bookingId,
            HttpServletRequest httpRequest) {
        Optional<Booking> bookingOpt = bookingRepository.findById(bookingId);
        if (bookingOpt.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND)
                    .body(Map.of("message", "Không tìm thấy đơn đặt sân #" + bookingId));
        }

        Booking booking = bookingOpt.get();
        BigDecimal amount = booking.getTotalPrice() != null ? booking.getTotalPrice() : BigDecimal.ZERO;
        String orderId = "SB_" + booking.getId() + "_" + System.currentTimeMillis();
        String orderInfo = "Thanh toan dat san SportBook #" + booking.getId();

        Payment payment = Payment.builder()
                .booking(booking)
                .amount(amount)
                .momoTransactionId(orderId)
                .status("Pending")
                .createdAt(LocalDateTime.now())
                .build();
        paymentRepository.save(payment);

        String payUrl = momoService.createPaymentUrl(orderId, amount, orderInfo);
        String mode = "momo_sandbox";

        if (payUrl == null || payUrl.isBlank()) {
            int port = httpRequest.getServerPort();
            String portPart = (port == 80 || port == 443) ? "" : ":" + port;
            String origin = httpRequest.getScheme() + "://" + httpRequest.getServerName() + portPart;
            payUrl = origin + "/api/Payments/gateway/" + orderId;
            mode = "momo_gateway_fallback";
            log.info("Using local MoMo QR gateway fallback for orderId={} -> {}", orderId, payUrl);
        }

        Map<String, Object> res = new HashMap<>();
        res.put("payUrl", payUrl);
        res.put("orderId", orderId);
        res.put("mode", mode);
        return ResponseEntity.ok(res);
    }

    @GetMapping(value = "/gateway/{orderId}", produces = MediaType.TEXT_HTML_VALUE)
    public ResponseEntity<String> renderGatewayPage(@PathVariable String orderId) {
        Optional<Payment> paymentOpt = paymentRepository.findByMomoTransactionId(orderId);
        if (paymentOpt.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(buildSimpleResultHtml(
                    "Không tìm thấy giao dịch",
                    "Mã giao dịch " + escapeHtml(orderId) + " không tồn tại trong hệ thống.",
                    false
            ));
        }

        Payment payment = paymentOpt.get();
        Booking booking = payment.getBooking();
        BigDecimal amount = payment.getAmount() != null ? payment.getAmount() : BigDecimal.ZERO;
        String amountPlain = amount.setScale(0, RoundingMode.HALF_UP).toPlainString();
        String amountFormatted = formatVnd(amount);

        String fieldName = booking != null && booking.getFieldName() != null
                ? booking.getFieldName() : "Sân SportBook";
        String subCourtName = booking != null && booking.getSubCourt() != null && booking.getSubCourt().getName() != null
                ? booking.getSubCourt().getName() : "";
        String bookingDate = booking != null && booking.getBookingDate() != null
                ? booking.getBookingDate().toString() : "--";
        String timeRange = (booking != null && booking.getStartTime() != null && booking.getEndTime() != null)
                ? booking.getStartTime().toString().substring(0, Math.min(5, booking.getStartTime().toString().length()))
                  + " - "
                  + booking.getEndTime().toString().substring(0, Math.min(5, booking.getEndTime().toString().length()))
                : "--";
        String statusText = payment.getStatus() != null ? payment.getStatus() : "Pending";

        String qrContent = "2|99|0901234567|SportBook||0|0|" + amountPlain + "|" + orderId + "|transfer_myqr";
        String qrBase64 = generateQrBase64(qrContent, 260, 260);
        String qrHtml = qrBase64 != null
                ? "<img class='qr' src='data:image/png;base64," + qrBase64 + "' alt='QR MoMo' />"
                : "<div class='qr-fallback'>Mã giao dịch: " + escapeHtml(orderId) + "</div>";

        String actionButtons = "Pending".equalsIgnoreCase(statusText)
                ? "<form method='post' action='/api/Payments/gateway/" + escapeHtml(orderId) + "/confirm?resultCode=0'>"
                  + "<button type='submit' class='btn btn-confirm'>Xác nhận đã thanh toán thành công</button>"
                  + "</form>"
                  + "<form method='post' action='/api/Payments/gateway/" + escapeHtml(orderId) + "/confirm?resultCode=1006'>"
                  + "<button type='submit' class='btn btn-cancel'>Hủy giao dịch</button>"
                  + "</form>"
                : "<div class='notice'>Giao dịch này đã ở trạng thái: <b>" + escapeHtml(statusText)
                  + "</b>. Bạn có thể quay lại ứng dụng SportBook.</div>";

        String html = "<!DOCTYPE html><html lang='vi'><head><meta charset='UTF-8'/>"
                + "<meta name='viewport' content='width=device-width, initial-scale=1.0'/>"
                + "<title>Cổng thanh toán MoMo - SportBook</title>"
                + "<style>"
                + "body{margin:0;padding:16px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;background:#fdf2f8;color:#1f2937;}"
                + ".card{max-width:420px;margin:0 auto;background:#fff;border-radius:18px;box-shadow:0 10px 28px rgba(165,0,100,.14);overflow:hidden;border:1px solid #fbcfe8;}"
                + ".header{background:linear-gradient(135deg,#a50064,#d82d8b);color:#fff;padding:18px 20px;text-align:center;}"
                + ".header h1{margin:0;font-size:20px;font-weight:800;letter-spacing:.2px;}"
                + ".header p{margin:6px 0 0;font-size:13px;opacity:.92;}"
                + ".body{padding:20px;}"
                + ".qr-wrap{text-align:center;background:#fff5fa;border:1px dashed #d82d8b;border-radius:14px;padding:14px;margin-bottom:16px;}"
                + ".qr{width:220px;height:220px;border-radius:10px;background:#fff;padding:6px;}"
                + ".qr-fallback{padding:24px;font-weight:600;color:#a50064;}"
                + ".amount{font-size:26px;font-weight:800;color:#a50064;text-align:center;margin:4px 0 12px;}"
                + ".info{background:#f9fafb;border-radius:12px;padding:12px 14px;font-size:14px;margin-bottom:16px;border:1px solid #e5e7eb;}"
                + ".row{display:flex;justify-content:space-between;padding:5px 0;gap:12px;}"
                + ".label{color:#6b7280;}"
                + ".val{font-weight:600;text-align:right;word-break:break-word;}"
                + ".btn{width:100%;padding:13px;border:none;border-radius:12px;font-size:15px;font-weight:700;cursor:pointer;margin-top:10px;}"
                + ".btn-confirm{background:#a50064;color:#fff;}"
                + ".btn-cancel{background:#f3f4f6;color:#374151;border:1px solid #d1d5db;}"
                + ".notice{background:#ecfdf5;border:1px solid #a7f3d0;color:#065f46;padding:12px;border-radius:10px;font-size:14px;text-align:center;}"
                + ".foot{font-size:12px;color:#6b7280;text-align:center;margin-top:14px;line-height:1.45;}"
                + "</style></head><body>"
                + "<div class='card'>"
                + "<div class='header'><h1>Ví MoMo · SportBook</h1><p>Quét mã QR để hoàn tất đặt sân</p></div>"
                + "<div class='body'>"
                + "<div class='qr-wrap'>" + qrHtml + "<div style='font-size:12px;color:#9d174d;margin-top:8px'>Mở ứng dụng MoMo để quét mã thanh toán</div></div>"
                + "<div class='amount'>" + escapeHtml(amountFormatted) + "</div>"
                + "<div class='info'>"
                + "<div class='row'><span class='label'>Mã giao dịch</span><span class='val'>" + escapeHtml(orderId) + "</span></div>"
                + "<div class='row'><span class='label'>Sân đặt</span><span class='val'>" + escapeHtml(fieldName + (subCourtName.isEmpty() ? "" : " - " + subCourtName)) + "</span></div>"
                + "<div class='row'><span class='label'>Ngày chơi</span><span class='val'>" + escapeHtml(bookingDate) + "</span></div>"
                + "<div class='row'><span class='label'>Khung giờ</span><span class='val'>" + escapeHtml(timeRange) + "</span></div>"
                + "<div class='row'><span class='label'>Trạng thái</span><span class='val'>" + escapeHtml(statusText) + "</span></div>"
                + "</div>"
                + actionButtons
                + "<p class='foot'>Chế độ cổng QR dự phòng (khi MoMo Sandbox tạm không phản hồi).</p>"
                + "</div></div></body></html>";

        return ResponseEntity.ok(html);
    }

    @PostMapping(value = "/gateway/{orderId}/confirm", produces = MediaType.TEXT_HTML_VALUE)
    public ResponseEntity<String> confirmGatewayPayment(
            @PathVariable String orderId,
            @RequestParam(defaultValue = "0") int resultCode) {
        Map<String, Object> result = applyPaymentResult(orderId, resultCode);
        if (result.containsKey("notFound")) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(buildSimpleResultHtml(
                    "Không tìm thấy giao dịch",
                    "Mã giao dịch " + escapeHtml(orderId) + " không tồn tại.",
                    false
            ));
        }

        if (resultCode == 0) {
            return ResponseEntity.ok(buildSimpleResultHtml(
                    "Thanh toán MoMo thành công!",
                    "Đơn đặt sân (mã giao dịch: " + escapeHtml(orderId) + ") đã được xác nhận. Vui lòng quay lại ứng dụng SportBook và kéo xuống làm mới tab Lịch đặt.",
                    true
            ));
        }
        return ResponseEntity.ok(buildSimpleResultHtml(
                "Đã hủy thanh toán",
                "Giao dịch " + escapeHtml(orderId) + " đã bị hủy (mã: " + resultCode + "). Bạn có thể quay lại ứng dụng SportBook để thanh toán lại hoặc hủy đơn.",
                false
        ));
    }

    @PostMapping("/momo-return")
    public ResponseEntity<?> momoReturn(@RequestBody Map<String, Object> payload) {
        String orderId = payload.get("orderId") != null ? payload.get("orderId").toString() : null;
        int resultCode = parseResultCode(payload.get("resultCode"));
        if (orderId == null || orderId.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("Status", "Error", "Message", "Thiếu orderId"));
        }

        Map<String, Object> result = applyPaymentResult(orderId, resultCode);
        if (result.containsKey("notFound")) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND)
                    .body(Map.of("Status", "Error", "Message", "Không tìm thấy giao dịch " + orderId));
        }
        return ResponseEntity.ok(result);
    }

    @PostMapping("/ipn")
    public ResponseEntity<?> momoIpn(@RequestBody Map<String, Object> payload) {
        String orderId = payload.get("orderId") != null ? payload.get("orderId").toString() : null;
        int resultCode = parseResultCode(payload.get("resultCode"));
        if (orderId == null || orderId.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("Status", "Error", "Message", "Thiếu orderId"));
        }

        Map<String, Object> result = applyPaymentResult(orderId, resultCode);
        if (result.containsKey("notFound")) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND)
                    .body(Map.of("Status", "Error", "Message", "Không tìm thấy giao dịch " + orderId));
        }
        return ResponseEntity.ok(result);
    }

    private Map<String, Object> applyPaymentResult(String orderId, int resultCode) {
        Payment payment = paymentRepository.findByMomoTransactionId(orderId).orElse(null);
        Booking booking = payment != null ? payment.getBooking() : null;

        if (booking == null) {
            Integer parsedBookingId = extractBookingId(orderId);
            if (parsedBookingId != null) {
                booking = bookingRepository.findById(parsedBookingId).orElse(null);
            }
        }

        if (payment == null && booking == null) {
            return Map.of("notFound", true);
        }

        String paymentStatus = (resultCode == 0) ? "Completed" : "Failed";
        if (payment != null) {
            payment.setStatus(paymentStatus);
            paymentRepository.save(payment);
        }

        String bookingStatus = booking != null ? booking.getStatus() : null;
        if (booking != null && resultCode == 0 && !"Cancelled".equalsIgnoreCase(booking.getStatus())) {
            booking.setStatus("Confirmed");
            bookingRepository.save(booking);
            bookingStatus = "Confirmed";

            Map<String, Object> update = new HashMap<>();
            update.put("id", booking.getId());
            update.put("status", "Confirmed");
            messagingTemplate.convertAndSend("/topic/bookings", update);
        }

        Map<String, Object> res = new HashMap<>();
        res.put("Status", "Success");
        res.put("orderId", orderId);
        res.put("paymentStatus", paymentStatus);
        res.put("bookingStatus", bookingStatus);
        return res;
    }

    private Integer extractBookingId(String orderId) {
        try {
            if (orderId.startsWith("SB_")) {
                String[] parts = orderId.split("_");
                if (parts.length >= 2) return Integer.parseInt(parts[1]);
            }
            if (orderId.startsWith("Booking_")) {
                return Integer.parseInt(orderId.substring("Booking_".length()));
            }
            if (orderId.matches("\\d+")) {
                return Integer.parseInt(orderId);
            }
        } catch (NumberFormatException ignored) {
        }
        return null;
    }

    private int parseResultCode(Object raw) {
        if (raw instanceof Number num) return num.intValue();
        if (raw != null) {
            try {
                return Integer.parseInt(raw.toString().trim());
            } catch (NumberFormatException ignored) {
            }
        }
        return -1;
    }

    private String generateQrBase64(String content, int width, int height) {
        try {
            QRCodeWriter writer = new QRCodeWriter();
            BitMatrix matrix = writer.encode(content, BarcodeFormat.QR_CODE, width, height);
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            MatrixToImageWriter.writeToStream(matrix, "PNG", out);
            return Base64.getEncoder().encodeToString(out.toByteArray());
        } catch (Exception e) {
            log.error("Failed to generate QR code", e);
            return null;
        }
    }

    private String formatVnd(BigDecimal amount) {
        NumberFormat nf = NumberFormat.getInstance(new Locale("vi", "VN"));
        return nf.format(amount.setScale(0, RoundingMode.HALF_UP)) + "đ";
    }

    private String escapeHtml(String text) {
        if (text == null) return "";
        return text.replace("&", "&amp;")
                .replace("<", "&lt;")
                .replace(">", "&gt;")
                .replace("\"", "&quot;")
                .replace("'", "&#39;");
    }

    private String buildSimpleResultHtml(String title, String message, boolean success) {
        String accent = success ? "#16a34a" : "#dc2626";
        String bg = success ? "#f0fdf4" : "#fef2f2";
        String icon = success ? "✓" : "!";
        return "<!DOCTYPE html><html lang='vi'><head><meta charset='UTF-8'/>"
                + "<meta name='viewport' content='width=device-width, initial-scale=1.0'/>"
                + "<title>" + escapeHtml(title) + "</title>"
                + "<style>"
                + "body{margin:0;padding:24px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;background:" + bg + ";color:#1f2937;}"
                + ".card{max-width:420px;margin:40px auto;background:#fff;border-radius:18px;padding:28px 22px;text-align:center;box-shadow:0 8px 24px rgba(0,0,0,.08);}"
                + ".icon{width:64px;height:64px;line-height:64px;border-radius:50%;background:" + accent + ";color:#fff;font-size:32px;font-weight:800;margin:0 auto 16px;}"
                + "h1{font-size:21px;margin:0 0 10px;color:" + accent + ";}"
                + "p{font-size:14.5px;line-height:1.55;color:#374151;margin:0;}"
                + "</style></head><body><div class='card'>"
                + "<div class='icon'>" + icon + "</div>"
                + "<h1>" + escapeHtml(title) + "</h1>"
                + "<p>" + message + "</p>"
                + "</div></body></html>";
    }
}
