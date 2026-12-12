import 'dart:convert';

import 'package:http/http.dart';

import '../data/api_response.dart';
import '../data/response_login.dart';
import 'base_api.dart';
import '../observability/app_observability.dart';

class Authapi {
  BaseApi baseApi = BaseApi();

  Future<String?> registrationMode() async {
    try {
      final response = await baseApi
          .get(Uri.parse('v2/auth/registration/driver'))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      final mode = body['data']['mode'];
      return mode == 'open' || mode == 'invite_only' || mode == 'paused'
          ? mode as String
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<ApiResponseModel<ResponseLogin?>> login(
    String password,
    String email,
  ) async {
    try {
      var bodyObj = {"identifier": email, "password": password};
      Response response = await baseApi.post(
        Uri.parse("v2/auth/login"),
        headers:
            <String, String>{}
              ..putIfAbsent('Content-Type', () => 'application/json')
              ..putIfAbsent('Accept', () => 'application/json'),
        body: bodyObj,
      );

      if (response.statusCode == 200) {
        final decodedBody = jsonDecode(response.body);
        final loginPayload =
            decodedBody is Map<String, dynamic>
                ? (decodedBody["data"] is Map<String, dynamic>
                    ? decodedBody["data"]
                    : decodedBody)
                : null;

        if (loginPayload != null && loginPayload.containsKey("token")) {
          ResponseLogin responseLogin = ResponseLogin.fromJson(loginPayload);
          AppObservability.setUserContext(
            userId: responseLogin.user?.id,
            role: responseLogin.user?.role,
          );
          await AppObservability.event(
            'login_success',
            parameters: {'auth_method': 'password'},
          );
          return ApiResponseModel(response, responseLogin);
        } else {
          await AppObservability.event(
            'login_failure',
            parameters: {'auth_method': 'password', 'reason': 'missing_token'},
          );
          return ApiResponseModel(response, null);
        }
      } else {
        await AppObservability.event(
          'login_failure',
          parameters: {
            'auth_method': 'password',
            'reason': 'http_${response.statusCode}',
          },
        );
        return ApiResponseModel(response, null);
      }
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'login_exception',
      );
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }

  Future<ApiResponseModel<ResponseLogin?>> loginWithPhone(String phone) async {
    try {
      var body = {"phone": phone};
      Response response = await baseApi.post(
        Uri.parse("users/auth-phone"),
        headers:
            <String, String>{}
              ..putIfAbsent('Content-Type', () => 'application/json')
              ..putIfAbsent('Accept', () => 'application/json'),
        body: body,
      );

      if (response.statusCode == 200) {
        ResponseLogin responseLogin = ResponseLogin.fromJson(
          jsonDecode(response.body)["data"],
        );
        return ApiResponseModel(response, responseLogin);
      } else {
        return ApiResponseModel(response, null);
      }
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }

  Future<ApiResponseModel<ResponseLogin?>> signUp(
    String phone,
    String cpf,
    String name,
    String lastName,
    String email,
    String password, {
    String? inviteCode,
  }) async {
    try {
      var body = {
        "name": "$name $lastName",
        "email": email,
        "password": password,
        "phone": phone,
        "cpf": cpf,
        "role": "driver",
        if (inviteCode?.trim().isNotEmpty == true)
          "inviteCode": inviteCode!.trim(),
      };

      Response response = await baseApi.post(
        Uri.parse("v2/auth/register"),
        headers:
            <String, String>{}
              ..putIfAbsent('Content-Type', () => 'application/json')
              ..putIfAbsent('Accept', () => 'application/json'),
        body: body,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decodedBody = jsonDecode(response.body);

        if (decodedBody is Map<String, dynamic>) {
          if (decodedBody.containsKey('data')) {
            ResponseLogin responseLogin = ResponseLogin.fromJson(
              decodedBody['data'],
            );
            await AppObservability.event(
              'signup_completed',
              parameters: {'role': 'driver'},
            );
            return ApiResponseModel(response, responseLogin);
          } else {
            ResponseLogin responseLogin = ResponseLogin.fromJson(decodedBody);
            await AppObservability.event(
              'signup_completed',
              parameters: {'role': 'driver'},
            );
            return ApiResponseModel(response, responseLogin);
          }
        }
        return ApiResponseModel(response, null);
      } else {
        await AppObservability.event(
          'signup_failure',
          parameters: {
            'role': 'driver',
            'reason': 'http_${response.statusCode}',
          },
        );
        return ApiResponseModel(response, null);
      }
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'signup_exception',
      );
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }

  Future<ApiResponseModel<void>> sendSignupEmailVerificationCode() async {
    try {
      final response = await baseApi.post(
        Uri.parse('v2/auth/email/send-code'),
        headers: await baseApi.getHeaders(),
        body: const <String, dynamic>{},
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ApiResponseModel(response, null);
      }

      return ApiResponseModel(response, null);
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }

  Future<ApiResponseModel<ResponseLogin?>> verifySignupEmailCode(
    String code,
  ) async {
    try {
      final response = await baseApi.post(
        Uri.parse('v2/auth/email/verify'),
        headers: await baseApi.getHeaders(),
        body: {'code': code.trim()},
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        return ApiResponseModel(response, ResponseLogin.fromJson(decoded));
      }

      return ApiResponseModel(response, null);
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }

  Future<ApiResponseModel<Map<String, String>?>> verifyEmail(
    int id,
    String email,
  ) async {
    try {
      var body = {"id": "$id", "email": email};

      Response response = await baseApi.post(
        Uri.parse("users/verify-email"),
        body: body,
      );

      if (response.statusCode == 200) {
        Map<String, String>? responseVerifyEmail =
            jsonDecode(response.body)["data"];
        return ApiResponseModel(response, responseVerifyEmail);
      } else {
        return ApiResponseModel(response, null);
      }
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }

  Future<ApiResponseModel<Map<String, String>?>> updateUsers(
    String phone,
    String name,
    String lastName,
    String email,
    String password,
  ) async {
    try {
      var body = {
        "name": "$name $lastName",
        "email": email,
        "password": password,
        "phone": phone,
        "role": "passenger",
      };

      Response response = await baseApi.patch(Uri.parse("users/1"), body: body);

      if (response.statusCode == 200) {
        Map<String, String>? responseUpdate = jsonDecode(response.body)["data"];
        return ApiResponseModel(response, responseUpdate);
      } else {
        return ApiResponseModel(response, null);
      }
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, null);
    }
  }
  // ... (Mantenha os outros métodos: login, signUp, etc)

  Future<ApiResponseModel<bool>> sendForgotPasswordEmail(String email) async {
    try {
      var bodyObj = {"email": email};

      Response response = await baseApi.post(
        Uri.parse("v2/auth/forgot-password"),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: bodyObj,
      );

      if (response.statusCode == 200) {
        return ApiResponseModel(response, true);
      } else {
        return ApiResponseModel(response, false);
      }
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, false);
    }
  }

  Future<ApiResponseModel<bool>> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    try {
      final response = await baseApi.post(
        Uri.parse('v2/auth/reset-password'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: {'email': email, 'code': code, 'newPassword': newPassword},
      );

      return ApiResponseModel(
        response,
        response.statusCode >= 200 && response.statusCode < 300,
      );
    } catch (error, stackTrace) {
      return ApiResponseModel.fromException(error, stackTrace, false);
    }
  }
}
