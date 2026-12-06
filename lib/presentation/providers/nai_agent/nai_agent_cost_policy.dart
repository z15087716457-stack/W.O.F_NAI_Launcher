import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Never auto-approve NAI generation requests. Every generation initiated from
/// Agent tools must be confirmed by an explicit user button click.
bool naiAgentCanAutoApproveCost(Ref ref, int totalAnlas) => false;
