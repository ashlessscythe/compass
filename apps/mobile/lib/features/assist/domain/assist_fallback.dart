import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/assist/domain/assist_request.dart';

/// The cloud allowance ran out (or calls came too fast).
class AssistLimitNotice {
  const AssistLimitNotice({required this.daily, this.pro = false, this.perDay});

  /// Today's allowance is used up (else: slow down for a minute).
  final bool daily;
  final bool pro;
  final int? perDay;
}

/// What came of asking the smart fallback.
class AssistResult {
  const AssistResult(this.command, {this.limit});

  static const nothing = AssistResult(AssistCommand.none);

  final AssistCommand command;
  final AssistLimitNotice? limit;
}

/// What voice mode and quick add need from the smart fallback; the app's
/// AssistService implements it, tests use a fake.
abstract interface class AssistFallback {
  Future<AssistResult> interpret(AssistRequest request);

  /// One voice turn: whether the rules read it.
  void noteTurn({required bool handled});

  /// An unread sentence that looked like chatter, so it wasn't sent.
  void noteGated();

  /// The answer to "I think you mean …. Okay?".
  void noteConfirm({required bool yes});
}
