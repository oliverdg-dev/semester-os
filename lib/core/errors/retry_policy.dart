/// Default retry policy for every provider: no automatic retries, so failures
/// surface as ErrorState immediately (ARCHITECTURE §4). Database read providers
/// opt in to one retry with [databaseReadRetry].
Duration? noRetry(int retryCount, Object error) => null;

/// One retry after 200 ms for providers that read the database.
Duration? databaseReadRetry(int retryCount, Object error) =>
    retryCount < 1 ? const Duration(milliseconds: 200) : null;
