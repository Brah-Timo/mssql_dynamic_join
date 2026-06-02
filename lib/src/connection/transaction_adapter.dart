// Re-export TransactionAdapter from its canonical home so that existing
// imports of this file continue to compile without change.
//
// TransactionAdapter must live in the same library as MssqlDriverAdapter
// because Dart's `abstract interface class` can only be extended within
// the declaring library, and TransactionAdapter extends MssqlDriverAdapter.
export 'mssql_driver_adapter.dart' show TransactionAdapter;
