/// Model representing receipt email API response
class ReceiptResponseModel {
  final bool sent;
  final String to;

  const ReceiptResponseModel({
    this.sent = false,
    this.to = '',
  });

  factory ReceiptResponseModel.fromJson(Map<String, dynamic> json) {
    return ReceiptResponseModel(
      sent: json['sent'] == true,
      to: json['to']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'sent': sent,
        'to': to,
      };
}
