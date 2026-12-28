import 'dart:isolate';

Future<T> runOffMainThread<T>(T Function() computation) =>
    Isolate.run(computation);
