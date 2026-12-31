/// Browser builds surface transport failures as [DioExceptionType.connectionError];
/// raw dart:io exceptions do not exist here.
bool isNetworkIoError(Object? error) => false;
