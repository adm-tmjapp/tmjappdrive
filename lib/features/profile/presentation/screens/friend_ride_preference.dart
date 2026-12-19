import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tmjappdrive/api/base_api.dart';

class FriendRidePreference extends StatefulWidget {
  const FriendRidePreference({super.key, this.api});
  final BaseApi? api;

  @override
  State<FriendRidePreference> createState() => _FriendRidePreferenceState();
}

class _EmailNotVerified implements Exception {
  const _EmailNotVerified();
}

class _FriendRidePreferenceState extends State<FriendRidePreference> {
  late final BaseApi _api = widget.api ?? BaseApi();
  static final _path = Uri.parse('v2/driver/friend-ride/preference');
  bool? _enabled;
  bool _busy = true;
  bool _emailNotVerified = false;
  static const _verifyEmailMessage =
      'Confirme o e-mail da conta antes de autorizar a busca pela Corrida Amigo.';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _apply(int code, String body) {
    if (code == 403) {
      final error = jsonDecode(body);
      if (error is Map && error['code'] == 'EMAIL_NOT_VERIFIED') {
        throw const _EmailNotVerified();
      }
    }
    if (code != 200) throw const FormatException();
    final enabled = (jsonDecode(body) as Map<String, dynamic>)['enabled'];
    if (enabled is! bool) throw const FormatException();
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _emailNotVerified = false;
      });
    }
  }

  void _markUnavailable(Object error) {
    if (mounted) {
      setState(() {
        _enabled = null;
        _emailNotVerified = error is _EmailNotVerified;
      });
    }
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final result = await _api.get(_path);
      _apply(result.statusCode, result.body);
    } catch (error) {
      _markUnavailable(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(bool enabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _api.put(_path, body: {'enabled': enabled});
      _apply(result.statusCode, result.body);
    } catch (error) {
      if (!mounted) return;
      _markUnavailable(error);
      if (!_emailNotVerified) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível confirmar a alteração. Verifique novamente.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    if (enabled == null) {
      return ListTile(
        title: const Text(
          'Corrida Amigo',
          style: TextStyle(color: Colors.white),
        ),
        subtitle: Text(
          _busy
              ? 'Carregando preferência…'
              : _emailNotVerified
              ? _verifyEmailMessage
              : 'Preferência indisponível',
          style: const TextStyle(color: Color(0xFF94A3B8)),
        ),
        trailing:
            _busy
                ? null
                : TextButton(
                  onPressed: _load,
                  child: const Text('Tentar de novo'),
                ),
      );
    }
    return SwitchListTile(
      title: const Text(
        'Permitir busca pelo meu telefone',
        style: TextStyle(color: Colors.white),
      ),
      subtitle: const Text(
        'Quem já sabe seu número pode encontrar você na Corrida Amigo enquanto você estiver online. O app não mostra seu telefone na busca.',
        style: TextStyle(color: Color(0xFF94A3B8)),
      ),
      value: enabled,
      onChanged: _busy ? null : _change,
    );
  }
}
