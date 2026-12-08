/// Typed result wrapper for API calls so callers can distinguish empty data
/// from network/server failures and display actionable retry UI.
class ApiResult<T> {
  final T? data;
  final String? error;
  final int? statusCode;

  const ApiResult._({this.data, this.error, this.statusCode});

  const ApiResult.ok(T data, {int? statusCode})
      : this._(data: data, statusCode: statusCode ?? 200);

  const ApiResult.err(String error, {int? statusCode})
      : this._(error: error, statusCode: statusCode);

  bool get isOk => error == null;
  bool get isUnauthorized => statusCode == 401;
}
