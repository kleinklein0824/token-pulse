import 'dart:io';

/// Whether [error] is a raw socket / HTTP stream failure on IO platforms.
bool isNetworkIoError(Object? error) => error is SocketException || error is HttpException;
