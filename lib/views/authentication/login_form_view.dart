import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:piwigo_ng/app.dart';
import 'package:piwigo_ng/components/buttons/animated_piwigo_button.dart';
import 'package:piwigo_ng/components/snackbars.dart';
import 'package:piwigo_ng/network/api_error.dart';
import 'package:piwigo_ng/network/authentication.dart';
import 'package:piwigo_ng/services/preferences_service.dart';
import 'package:piwigo_ng/utils/localizations.dart';
import 'package:piwigo_ng/views/authentication/login_settings_page.dart';
import 'package:rounded_loading_button/rounded_loading_button.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import '../../components/fields/app_field.dart';
import '../album/root_album_page.dart';

class LoginFormView extends StatefulWidget {
  const LoginFormView({
    Key? key,
    this.autoLogin = false,
  }) : super(key: key);

  final bool autoLogin;

  @override
  State<LoginFormView> createState() => _LoginFormViewState();
}

class _LoginFormViewState extends State<LoginFormView> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _connectionNameController = TextEditingController();
    String _connectionName = '';
      List<Map<String, dynamic>> _savedConnections = [];

  final GlobalKey _urlKey = GlobalKey();
  final RoundedLoadingButtonController _btnController = RoundedLoadingButtonController();

  String _url = '';
  String _username = '';
  String _password = '';

  bool _isSecured = true;
  bool _showPassword = false;
  bool _idError = false;
  bool _urlError = false;

  @override
  initState() {
    super.initState();
    _initFields();
  }

  Future<void> _initFields() async {
    FlutterSecureStorage storage = const FlutterSecureStorage();
    SharedPreferences prefs = await SharedPreferences.getInstance();
        String? savedJson = prefs.getString('SAVED_CONNECTIONS');
        if (savedJson != null) {
          setState(() {
            _savedConnections = List<Map<String, dynamic>>.from(jsonDecode(savedJson));
          });
        }

    String? url = prefs.getString(Preferences.serverUrlKey);
    if (url == null || url.isEmpty) return;
    List<String> urlFields = url.split('://');
    _isSecured = urlFields.first == 'https';
    _url = urlFields.last.substring(0, urlFields.last.lastIndexOf('/'));
    _urlController.text = _url;
        _connectionName = prefs.getString('CONNECTION_NAME_KEY') ?? '';
        _connectionNameController.text = _connectionName;
    if (Preferences.getRememberCredentials) {
      _username = await storage.read(key: Preferences.usernameKey) ?? '';
      _password = await storage.read(key: Preferences.passwordKey) ?? '';
      _usernameController.text = _username;
      _passwordController.text = _password;
    }
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      if (mounted) {
        bool isError = !_urlValidator(url);
        if (_urlError != isError) {
          setState(() {
            _urlError = isError;
          });
        }
      }
      if (widget.autoLogin) _onLogin();
    });
  }

  bool _urlValidator(String? value) {
    RegExp urlCheck = RegExp(
      r"[-a-zA-Z0-9@:%._\+~#=]{1,256}\.[a-zA-Z0-9()]{1,256}\b([-a-zA-Z0-9()@:%_\+.~#?&//=]*)",
    );
    if (value == null || value.isEmpty || !urlCheck.hasMatch(value)) {
      return false;
    }
    return true;
  }

  void _onLoginError(ApiResponse result) {
    _btnController.error();
    setState(() {
      switch (result.error) {
        case ApiErrors.wrongLoginId:
          ScaffoldMessenger.of(context).showSnackBar(
            errorSnackBar(
              message: appStrings.loginError_message,
              icon: Icons.text_fields,
            ),
          );
          _idError = true;
          break;
        case ApiErrors.wrongServerUrl:
          ScaffoldMessenger.of(context).showSnackBar(
            errorSnackBar(
              message: appStrings.serverURLerror_title,
              icon: Icons.public_off,
            ),
          );
          _urlError = true;
          break;
        default:
        // ScaffoldMessenger.of(context).showSnackBar(
        //   errorSnackBar(
        //     message: appStrings.serverUnknownError_message,
        //   ),
        // );
      }
    });
  }

   Future<void> _onLoginSuccess(ApiResponse result) async {
     _btnController.success();
     await Future.delayed(const Duration(milliseconds: 300));
     if (!mounted) return;

     SharedPreferences prefs = await SharedPreferences.getInstance();
     FlutterSecureStorage storage = const FlutterSecureStorage();

     await prefs.setString('CONNECTION_NAME_KEY', _connectionName);

     // Si aucun nom n'est saisi, on affiche "identifiant @ url" pour les différencier
     String finalName = _connectionNameController.text.trim().isNotEmpty
         ? _connectionNameController.text.trim()
         : (_username.isNotEmpty ? '$_username @ $_url' : _url);

     // Clé unique pour stocker le mot de passe de CE compte précis dans le stockage sécurisé
     String securePwdKey = 'PWD_${_isSecured ? 'https' : 'http'}_${_url}_$_username';
     if (Preferences.getRememberCredentials && _password.isNotEmpty) {
       await storage.write(key: securePwdKey, value: _password);
     }

     // Supprime l'ancienne entrée UNIQUEMENT si c'est la même URL ET le même identifiant
     _savedConnections.removeWhere((item) =>
         item['url'] == _url &&
         item['isSecured'] == _isSecured &&
         item['username'] == _username);

     // Ajoute la connexion en tête de liste
     _savedConnections.insert(0, {
       'name': finalName,
       'url': _url,
       'isSecured': _isSecured,
       'username': _username,
       'pwdKey': securePwdKey,
     });

     await prefs.setString('SAVED_CONNECTIONS', jsonEncode(_savedConnections));

     Navigator.of(context).pushReplacementNamed(
       RootAlbumPage.routeName,
       arguments: {'isAdmin': appPreferences.getBool('IS_USER_ADMIN')},
     );
   }


  void _onLogin() async {
    // if (_urlError) return;
    App.scaffoldMessengerKey.currentState?.clearSnackBars();
    _btnController.start();
    try {
      var result = await loginUser(
        '${_isSecured ? 'https' : 'http'}://$_url/',
        username: _username,
        password: _password,
      );
      if (result.data == false || result.error != null) {
        _onLoginError(result);
      } else {
        TextInput.finishAutofillContext();
        await _onLoginSuccess(result);
      }
    } on Error catch (e) {
      debugPrint(e.toString());
      _btnController.error();
      ScaffoldMessenger.of(context).showSnackBar(
        errorSnackBar(
          message: appStrings.serverUnknownError_message,
        ),
      );
    }
    await Future.delayed(const Duration(seconds: 1));
    _btnController.reset();
  }
    Future<void> _deleteConnection(Map<String, dynamic> conn) async {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      FlutterSecureStorage storage = const FlutterSecureStorage();

      // Supprime le mot de passe associé du stockage sécurisé
      if (conn['pwdKey'] != null) {
        await storage.delete(key: conn['pwdKey']);
      }

      setState(() {
        _savedConnections.removeWhere(
          (item) =>
              item['url'] == conn['url'] &&
              item['isSecured'] == conn['isSecured'] &&
              item['username'] == conn['username'],
        );
      });
      await prefs.setString('SAVED_CONNECTIONS', jsonEncode(_savedConnections));
    }


  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
                            // --- DÉBUT DE L'AJOUT : Boutons dynamiques avec croix de suppression ---
                            if (_savedConnections.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 16.0),
                                child: Wrap(
                                  spacing: 8.0,
                                  runSpacing: 8.0,
                                  children: _savedConnections.map((conn) {
                                                                      children: _savedConnections.map((conn) {
                                    return Material(
                                      color: Theme.of(context).inputDecorationTheme.fillColor,
                                      borderRadius: BorderRadius.circular(10.0),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10.0),
                                        onTap: () async {
                                          FlutterSecureStorage storage = const FlutterSecureStorage();
                                          String savedPwd = '';

                                          if (conn['pwdKey'] != null) {
                                            savedPwd = await storage.read(key: conn['pwdKey']) ?? '';
                                          }

                                          setState(() {
                                            _isSecured = conn['isSecured'] ?? true;
                                            _url = conn['url'] ?? '';
                                            _urlController.text = _url;

                                            _connectionName = conn['name'] ?? '';
                                            _connectionNameController.text = _connectionName;

                                            _username = conn['username'] ?? '';
                                            _usernameController.text = _username;

                                            _password = savedPwd;
                                            _passwordController.text = _password;

                                            _idError = false;
                                            _urlError = !_urlValidator(_url);
                                          });
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.only(left: 12.0, right: 8.0, top: 8.0, bottom: 8.0),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.shortcut,
                                                size: 18,
                                                color: Theme.of(context).iconTheme.color,
                                              ),
                                              const SizedBox(width: 6.0),
                                              Text(
                                                conn['name'] ?? '',
                                                style: Theme.of(context).textTheme.bodyMedium,
                                              ),
                                              const SizedBox(width: 8.0),
                                              GestureDetector(
                                                onTap: () => _deleteConnection(conn),
                                                child: const Icon(
                                                  Icons.close,
                                                  color: Colors.orange,
                                                  size: 18,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            // --- FIN DE L'AJOUT ---

          AppField(
            key: _urlKey,
            margin: const EdgeInsets.symmetric(vertical: 4.0),
            padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 8.0),
            controller: _urlController,
            onChanged: (value) {
              bool isError = !_urlValidator(value);
              if (_urlError != isError) {
                _urlError = isError;
              }
              setState(() {
                _url = value;
              });
            },
            textInputAction: TextInputAction.next,
            autofillHints: [AutofillHints.url],
            prefix: _securedPrefix,
            hint: 'example.piwigo.com',
            error: _urlError,
          ),
                    // --- Champ URL existant au-dessus ---


                      // ... tes paramètres existants pour l'URL ...


                    // --- NOUVEAU CHAMP : Nom de la connexion ---
                    AppField(
                      margin: const EdgeInsets.symmetric(vertical: 8.0),
                      controller: _connectionNameController,
                      hint: 'ex: Serveur1, Serveur2...',
                      prefix: const Icon(Icons.label),
                      onChanged: (value) {
                        setState(() {
                          _connectionName = value;
                        });
                      },
                    ),

                    // --- Champ Identifiant existant en dessous ---

          AppField(
            margin: const EdgeInsets.symmetric(vertical: 4.0),
            padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 8.0),
            controller: _usernameController,
            onChanged: (value) {
              if (_idError) {
                _idError = false;
              }
              setState(() {
                _username = value;
              });
            },
            textInputAction: TextInputAction.next,
            autofillHints: [AutofillHints.username],
            hint: appStrings.login_userPlaceholder,
            error: _idError,
            prefix: const Icon(Icons.person),
            suffix: _username.isNotEmpty
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() {
                      _usernameController.clear();
                      _username = '';
                    }),
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(
                        Icons.clear,
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                  )
                : null,
          ),
          AppField(
            margin: const EdgeInsets.symmetric(vertical: 4.0),
            padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 8.0),
            controller: _passwordController,
            onFieldSubmitted: (String value) {
              FocusScope.of(context).unfocus();
              _onLogin();
            },
            onChanged: (value) {
              if (_idError) {
                _idError = false;
              }
              setState(() {
                _password = value;
              });
            },
            textInputAction: TextInputAction.done,
            autofillHints: [AutofillHints.password],
            obscureText: !_showPassword,
            hint: appStrings.login_passwordPlaceholder,
            error: _idError,
            prefix: GestureDetector(
              onTap: () => setState(() {
                _showPassword = !_showPassword;
              }),
              child: Icon(_showPassword ? Icons.lock_open : Icons.lock),
            ),
            suffix: _password.isNotEmpty
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() {
                      _passwordController.clear();
                      _password = '';
                    }),
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(
                        Icons.clear,
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                  )
                : null,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12.0),
            child: AnimatedPiwigoButton(
              controller: _btnController,
              // disabled: _urlError,
              color: Theme.of(context).primaryColor,
              onPressed: _onLogin,
              child: Text(
                appStrings.login,
                style: Theme.of(context).textTheme.displaySmall,
              ),
            ),
          ),
          TextButton(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => Theme.of(context).colorScheme.secondary,
              ),
            ),
            onPressed: () {
              Navigator.of(context).pushNamed(LoginSettingsPage.routeName);
            },
            child: Text(appStrings.login_advancedParameters),
          ),
        ],
      ),
    );
  }

  Widget get _securedPrefix {
    return GestureDetector(
      onTap: () => setState(() {
        _isSecured = !_isSecured;
      }),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: const Icon(Icons.public),
          ),
          Stack(
            clipBehavior: Clip.none,
            children: [
              Text(
                '${_isSecured ? 'https' : 'http'}://',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              Positioned(
                top: Theme.of(context).textTheme.bodyMedium?.fontSize,
                child: Text(
                  !_isSecured ? 'https' : 'http',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
