class ApiClient {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  static String getWebSocketUrl(String companyId, String idToken) {
    final apiUri = Uri.parse(baseUrl);

    final wsScheme = apiUri.scheme == 'https' ? 'wss' : 'ws';

    return Uri(
      scheme: wsScheme,
      host: apiUri.host,
      port: apiUri.hasPort ? apiUri.port : null,
      path: '/ws/companies/$companyId',
      // 브라우저 WebSocket은 헤더를 못 보내서 쿼리로 Firebase ID 토큰 전달
      queryParameters: {'token': idToken},
    ).toString();
  }

  static String getCustomerWebSocketUrl(String companyId) {
    final apiUri = Uri.parse(baseUrl);

    final wsScheme = apiUri.scheme == 'https' ? 'wss' : 'ws';

    return Uri(
      scheme: wsScheme,
      host: apiUri.host,
      port: apiUri.hasPort ? apiUri.port : null,
      path: '/ws/customers/companies/$companyId',
    ).toString();
  }
}
