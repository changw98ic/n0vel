import 'account_token_storage.dart';

String? get runtimeAccountGatewayBaseUrl => null;

AccountTokenStorage createAccountTokenStorage() =>
    InMemoryAccountTokenStorage();
