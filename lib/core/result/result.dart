import '../error/failures.dart';

/// 统一结果类型，使用 Dart 3 sealed class 实现
///
/// 用于 Domain 层 Repository / UseCase 返回值，统一表示成功与失败。
///
/// ```dart
/// Future<Result<List<Product>>> getProducts() async {
///   try {
///     final products = await remoteDataSource.fetchProducts();
///     return Result.success(products);
///   } on AppException catch (e) {
///     return Result.failure(e.toFailure());
///   }
/// }
/// ```
sealed class Result<T> {
  const Result();

  /// 成功结果
  factory Result.success(T value) = Success<T>;

  /// 失败结果
  factory Result.failure(Failure failure) = FailureResult<T>;

  /// 是否成功
  bool get isSuccess => this is Success<T>;

  /// 是否失败
  bool get isFailure => this is FailureResult<T>;

  /// 成功时的数据，失败时返回 null
  T? get dataOrNull => switch (this) {
        Success<T>(:final value) => value,
        FailureResult<T>() => null,
      };

  /// 失败时的错误，成功时返回 null
  Failure? get failureOrNull => switch (this) {
        Success<T>() => null,
        FailureResult<T>(:final failure) => failure,
      };

  /// 模式匹配
  R when<R>({
    required R Function(T data) onSuccess,
    required R Function(Failure failure) onFailure,
  }) => switch (this) {
        Success<T>(:final value) => onSuccess(value),
        FailureResult<T>(:final failure) => onFailure(failure),
      };
}

/// 成功结果
final class Success<T> extends Result<T> {
  const Success(this.value);

  final T value;
}

/// 失败结果
final class FailureResult<T> extends Result<T> {
  const FailureResult(this.failure);

  final Failure failure;
}
