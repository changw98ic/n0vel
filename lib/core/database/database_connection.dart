import 'database_connection_stub.dart'
    if (dart.library.html) 'database_connection_web.dart'
    if (dart.library.io) 'database_connection_native.dart'
    as connection;

import 'package:drift/drift.dart';

QueryExecutor openAppDatabaseConnection() =>
    connection.openAppDatabaseConnection();
