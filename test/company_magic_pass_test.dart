import 'package:flutter_test/flutter_test.dart';
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/methods/deposit_settings.dart';
import 'package:tablebid/services/company_api.dart';

Map<String, dynamic> _companyJson([Map<String, dynamic> extra = const {}]) => {
  'id': 'c1',
  'name': '매장',
  'invite_code': 'ABC',
  'region': '',
  'address': '',
  'sections': ['A'],
  'created_at': '2026-12-28T00:00:00Z',
  'updated_at': '2026-12-28T00:00:00Z',
  ...extra,
};

void main() {
  group('companyUpdateBody: 매직패스 수량 "보내지 않음"과 "null로 비우기" 구분', () {
    test('다른 설정만 바꾸면 magic_pass_quantity를 보내지 않는다(수량 유지)', () {
      final body = companyUpdateBody(bidDays: [1, 2], isBidEnd: false);
      expect(body, {
        'bid_days': [1, 2],
        'is_bid_end': false,
      });
      expect(body.containsKey('magic_pass_quantity'), isFalse);
      expect(body.containsKey('magic_pass_on'), isFalse);
    });

    test('스위치만 바꾸면 수량은 보내지 않는다(꺼도 수량 유지)', () {
      final body = companyUpdateBody(magicPassOn: false);
      expect(body, {'magic_pass_on': false});
    });

    test('수량 비우기: (value: null)이면 null을 그대로 보낸다', () {
      final body = companyUpdateBody(magicPassQuantity: (value: null));
      expect(body.containsKey('magic_pass_quantity'), isTrue);
      expect(body['magic_pass_quantity'], isNull);
    });

    test('0 저장: 0을 그대로 보낸다', () {
      final body = companyUpdateBody(magicPassQuantity: (value: 0));
      expect(body, {'magic_pass_quantity': 0});
    });

    test('스위치와 수량을 함께 보낼 수 있다', () {
      final body = companyUpdateBody(
        magicPassOn: true,
        magicPassQuantity: (value: 5),
      );
      expect(body, {'magic_pass_on': true, 'magic_pass_quantity': 5});
    });
  });

  group('CompanyModel.fromJson: 매직패스', () {
    test('필드가 없으면(구버전 서버) 꺼짐 / 미설정', () {
      final company = CompanyModel.fromJson(_companyJson());
      expect(company.magicPassOn, isFalse);
      expect(company.magicPassQuantity, isNull);
    });

    test('null이면 꺼짐 / 미설정', () {
      final company = CompanyModel.fromJson(
        _companyJson({'magic_pass_on': null, 'magic_pass_quantity': null}),
      );
      expect(company.magicPassOn, isFalse);
      expect(company.magicPassQuantity, isNull);
    });

    test('값이 있으면 그대로 읽는다(0 포함)', () {
      final on = CompanyModel.fromJson(
        _companyJson({'magic_pass_on': true, 'magic_pass_quantity': 5}),
      );
      expect(on.magicPassOn, isTrue);
      expect(on.magicPassQuantity, 5);

      final zero = CompanyModel.fromJson(
        _companyJson({'magic_pass_on': false, 'magic_pass_quantity': 0}),
      );
      expect(zero.magicPassOn, isFalse);
      expect(zero.magicPassQuantity, 0);
    });
  });

  group('companyUpdateBody: 예약금', () {
    test('다른 설정만 바꾸면 deposit_ratio·magic_pass_quantity를 보내지 않는다(비율 유지)', () {
      for (final body in [
        companyUpdateBody(bidDays: [1], isBidEnd: true),
        companyUpdateBody(magicPassOn: true),
        companyUpdateBody(isDeposit: false),
      ]) {
        expect(body.containsKey('deposit_ratio'), isFalse);
        expect(body.containsKey('magic_pass_quantity'), isFalse);
      }
      expect(companyUpdateBody(isDeposit: false), {'is_deposit': false});
    });

    test('비율 비우기: (value: null)이면 null을 그대로 보낸다', () {
      final body = companyUpdateBody(depositRatio: (value: null));
      expect(body.containsKey('deposit_ratio'), isTrue);
      expect(body['deposit_ratio'], isNull);
      expect(body.length, 1);
    });

    test('0과 100을 그대로 보낸다', () {
      expect(companyUpdateBody(depositRatio: (value: 0)), {'deposit_ratio': 0});
      expect(companyUpdateBody(depositRatio: (value: 100)), {
        'deposit_ratio': 100,
      });
    });
  });

  group('CompanyModel.fromJson: 예약금', () {
    test('필드가 없거나 null이면 꺼짐 / 미설정', () {
      for (final json in [
        _companyJson(),
        _companyJson({'is_deposit': null, 'deposit_ratio': null}),
      ]) {
        final company = CompanyModel.fromJson(json);
        expect(company.isDeposit, isFalse);
        expect(company.depositRatio, isNull);
      }
    });

    test('0과 100을 그대로 읽는다', () {
      expect(
        CompanyModel.fromJson(_companyJson({'deposit_ratio': 0})).depositRatio,
        0,
      );
      final full = CompanyModel.fromJson(
        _companyJson({'is_deposit': true, 'deposit_ratio': 100}),
      );
      expect(full.isDeposit, isTrue);
      expect(full.depositRatio, 100);
    });
  });

  group('saveDepositSettings: 저장 결과 반영', () {
    test('스위치만 끄면 비율은 보내지 않고 응답의 비율이 유지된다', () async {
      ({bool? isDeposit, ({int? value})? depositRatio})? sent;
      final result = await saveDepositSettings(
        previousOn: true,
        previousRatio: 30,
        on: false,
        update: ({isDeposit, depositRatio}) async {
          sent = (isDeposit: isDeposit, depositRatio: depositRatio);
          return CompanyModel.fromJson(
            _companyJson({'is_deposit': false, 'deposit_ratio': 30}),
          );
        },
      );
      expect(sent!.isDeposit, isFalse);
      expect(sent!.depositRatio, isNull); // 레코드 자체를 안 보냄 = 유지
      expect(result.error, isNull);
      expect(result.isDeposit, isFalse);
      expect(result.depositRatio, 30);
    });

    test('비율 비우기 성공 시 null로 갱신', () async {
      final result = await saveDepositSettings(
        previousOn: true,
        previousRatio: 30,
        ratio: (value: null),
        update: ({isDeposit, depositRatio}) async => CompanyModel.fromJson(
          _companyJson({'is_deposit': true, 'deposit_ratio': null}),
        ),
      );
      expect(result.error, isNull);
      expect(result.depositRatio, isNull);
    });

    test('저장 실패(403 등) 시 이전 값으로 되돌린다', () async {
      final result = await saveDepositSettings(
        previousOn: true,
        previousRatio: 30,
        on: false,
        ratio: (value: 50),
        update: ({isDeposit, depositRatio}) async =>
            throw Exception('Failed to update company: 403 Forbidden'),
      );
      expect(result.error.toString(), contains('403'));
      expect(result.isDeposit, isTrue);
      expect(result.depositRatio, 30);
    });

    test('서버가 값을 반영하지 않으면(구버전) 실패로 보고 되돌린다', () async {
      final result = await saveDepositSettings(
        previousOn: false,
        previousRatio: null,
        ratio: (value: 100),
        update: ({isDeposit, depositRatio}) async =>
            CompanyModel.fromJson(_companyJson()),
      );
      expect(result.error, isNotNull);
      expect(result.isDeposit, isFalse);
      expect(result.depositRatio, isNull);
    });
  });
}
