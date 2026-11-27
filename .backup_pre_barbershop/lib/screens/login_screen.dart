import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'customer_store_entry_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.onAuthenticated});

  final VoidCallback? onAuthenticated;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _isLoading = false;
  bool _isSendingReset = false;
  String? _errorMessage;
  String? _resetMessage;
  bool _resetMessageIsError = false;

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _resetMessage = null;
    });

    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      if (!mounted) return;
      widget.onAuthenticated?.call();
      // Navigation is handled by AuthGate
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'user-not-found' ||
            e.code == 'wrong-password' ||
            e.code == 'invalid-credential') {
          _errorMessage = 'E-mail ou senha incorretos.';
        } else if (e.code == 'invalid-email') {
          _errorMessage = 'E-mail inválido.';
        } else if (e.code == 'user-disabled') {
          _errorMessage = 'Esta conta foi desativada.';
        } else {
          _errorMessage = 'Ocorreu um erro na autenticação. Tente novamente.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Ocorreu um erro inesperado. Verifique sua conexão.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _emailController.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() {
        _resetMessage =
            'Informe um e-mail válido acima para receber as instruções.';
        _resetMessageIsError = true;
      });
      return;
    }

    setState(() {
      _isSendingReset = true;
      _resetMessage = null;
      _resetMessageIsError = false;
      _errorMessage = null;
    });

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      setState(() {
        _resetMessage =
            'Se houver uma conta associada a este e-mail, você receberá instruções para redefinir a senha.';
      });
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'user-not-found') {
          // Keep the same response to avoid confirming whether an account exists.
          _resetMessage =
              'Se houver uma conta associada a este e-mail, você receberá instruções para redefinir a senha.';
          _resetMessageIsError = false;
        } else if (error.code == 'invalid-email') {
          _resetMessage = 'Confira o endereço de e-mail informado.';
          _resetMessageIsError = true;
        } else if (error.code == 'too-many-requests') {
          _resetMessage =
              'Muitas tentativas. Aguarde um pouco antes de solicitar novamente.';
          _resetMessageIsError = true;
        } else if (error.code == 'network-request-failed') {
          _resetMessage =
              'Não foi possível conectar. Verifique sua conexão e tente novamente.';
          _resetMessageIsError = true;
        } else {
          _resetMessage =
              'Não foi possível solicitar a redefinição agora. Tente novamente mais tarde.';
          _resetMessageIsError = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _resetMessage =
            'Não foi possível solicitar a redefinição agora. Tente novamente mais tarde.';
        _resetMessageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _isSendingReset = false);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Entrar'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 80,
                  color: Colors.white,
                ),
                const SizedBox(height: 32),
                if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 24),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error.withOpacity(0.1),
                      border: Border.all(color: theme.colorScheme.error),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(color: theme.colorScheme.error),
                      textAlign: TextAlign.center,
                    ),
                  ),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'E-mail',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Informe seu e-mail.';
                    }
                    if (!value.contains('@')) {
                      return 'Informe um e-mail válido.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Senha',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Informe sua senha.';
                    }
                    return null;
                  },
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _isLoading || _isSendingReset
                        ? null
                        : _sendPasswordReset,
                    child: Text(_isSendingReset
                        ? 'Enviando instruções…'
                        : 'Esqueci minha senha'),
                  ),
                ),
                if (_resetMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: (_resetMessageIsError
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary)
                          .withOpacity(0.1),
                      border: Border.all(
                        color: _resetMessageIsError
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _resetMessage!,
                      style: TextStyle(
                        color: _resetMessageIsError
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                ElevatedButton(
                  onPressed: _isLoading || _isSendingReset ? null : _login,
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Entrar'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _isLoading || _isSendingReset
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const CustomerStoreEntryScreen(),
                            ),
                          ),
                  icon: const Icon(Icons.storefront_outlined),
                  label: const Text('Explorar vitrine sem entrar'),
                ),
                const SizedBox(height: 24),
                TextButton(
                  onPressed: _isLoading || _isSendingReset
                      ? null
                      : () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RegisterScreen(
                                onRegistered: widget.onAuthenticated,
                              ),
                            ),
                          );
                        },
                  child: const Text('Ainda não tem conta? Cadastre-se'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
