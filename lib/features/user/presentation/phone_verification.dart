import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/network/pokepedia_api.dart';
import '../../../core/errors/user_message.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/labeled_field.dart';
import '../../user/usecase/user_notifier.dart';
import '../../expansions/usecase/trading_notifier.dart';

final _phoneGateOpen = StateProvider<bool>((ref) => false);

Future<bool> showPhoneVerification(BuildContext context, WidgetRef ref) async {
  if (ref.read(_phoneGateOpen)) return false;
  final gate = ref.read(_phoneGateOpen.notifier);
  final account = ref.read(authProvider).valueOrNull?.id;
  if (account == null) return false;
  gate.state = true;
  try {
    final verified = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => Consumer(
        builder: (context, sheetRef, _) {
          sheetRef.listen(authProvider, (previous, next) {
            if (!next.isLoading && next.valueOrNull?.id != account) {
              Navigator.of(sheetContext).pop(false);
            }
          });
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Verifikasi nomor HP',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Verifikasi nomor HP lewat WhatsApp untuk melanjutkan transaksi.',
                  ),
                  const SizedBox(height: 16),
                  PhoneVerificationForm(
                    verified: false,
                    onVerified: () => Navigator.pop(sheetContext, true),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext, false),
                    child: const Text('Batal'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!context.mounted) return false;
    return verified == true &&
        ref.read(authProvider).valueOrNull?.id == account;
  } finally {
    gate.state = false;
  }
}

class _OtpButton extends StatelessWidget {
  const _OtpButton({
    required this.label,
    required this.loading,
    this.onPressed,
  });
  final String label;
  final bool loading;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: loading ? null : onPressed,
    child: loading
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label),
  );
}

/// Ports web's OTP box: type a number, receive a WhatsApp code, type it back.
///
/// Both halves go through `/api/otp/*` rather than Supabase — sending needs
/// the server's Fazpass key and verifying finishes with a `service_role`
/// RPC, so neither can run from the client.
class PhoneVerificationForm extends ConsumerStatefulWidget {
  const PhoneVerificationForm({
    super.key,
    required this.verified,
    this.onVerified,
  });
  final VoidCallback? onVerified;

  final bool verified;

  @override
  ConsumerState<PhoneVerificationForm> createState() =>
      PhoneVerificationFormState();
}

class PhoneVerificationFormState extends ConsumerState<PhoneVerificationForm> {
  String? _account;
  @override
  void initState() {
    super.initState();
    _account = ref.read(authProvider).valueOrNull?.id;
  }

  final _phone = TextEditingController();
  final _code = TextEditingController();

  /// The number the server normalised and actually sent to — verifying has
  /// to quote that, not whatever is still in the input.
  String? _sentTo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      // The route's own Indonesian message — rate limits, a taken number, a
      // wrong code — is better than anything restated here.
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    final normalised = await ref
        .read(phoneOtpRepositoryProvider)
        .send(_phone.text);
    if (!mounted || ref.read(authProvider).valueOrNull?.id != _account) return;
    setState(() => _sentTo = normalised);
    _toast('Kode dikirim ke $normalised');
  });

  Future<void> _verify() => _run(() async {
    await ref
        .read(phoneOtpRepositoryProvider)
        .verify(phone: _sentTo!, code: _code.text);
    if (!mounted || ref.read(authProvider).valueOrNull?.id != _account) return;
    setState(() {
      _sentTo = null;
      _code.clear();
    });
    ref.invalidate(privateProfileProvider);
    ref.invalidate(tradeEligibilityProvider);
    _toast('Nomor HP terverifikasi');
    widget.onVerified?.call();
  });

  void _toast(String message) {
    if (!mounted || ref.read(authProvider).valueOrNull?.id != _account) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message), persist: false));
  }

  @override
  Widget build(BuildContext context) {
    final awaitingCode = _sentTo != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!awaitingCode) ...[
          LabeledField(
            label: widget.verified ? 'Ganti nomor HP' : 'Nomor HP',
            child: TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              enabled: !_busy,
              // The send button reads this controller, which does not rebuild
              // on its own.
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '08xxxxxxxxx',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _OtpButton(
            label: 'Kirim Kode OTP',
            loading: _busy,
            onPressed: _phone.text.trim().isEmpty ? null : _send,
          ),
        ] else ...[
          LabeledField(
            label: 'Kode OTP',
            child: TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              enabled: !_busy,
              maxLength: 6,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '6 digit',
                counterText: '',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Kode dikirim lewat WhatsApp ke $_sentTo.',
            style: AppTypography.caption(context.mutedForeground),
          ),
          const SizedBox(height: 10),
          _OtpButton(
            label: 'Verifikasi',
            loading: _busy,
            onPressed: _code.text.trim().length == 6 ? _verify : null,
          ),
          TextButton(
            onPressed: _busy ? null : _send,
            child: const Text('Kirim ulang kode'),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _sentTo = null),
            child: const Text('Ganti nomor'),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: AppTypography.bodySm(context.appColors.error)),
        ],
      ],
    );
  }
}
