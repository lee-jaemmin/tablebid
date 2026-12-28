import 'package:flutter_test/flutter_test.dart';
import 'package:tablebid/models/company_model.dart';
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
}
