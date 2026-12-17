import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/network/repository/article_repository.dart';
import 'package:super_app/core/utils/html_utils.dart';

void main() {
  group('unescapeHtml', () {
    test('decodes decimal numeric entities such as en-dash and apostrophe', () {
      expect(
        unescapeHtml('Tim Indonesia &#8211; Al-Ula &#8217;26'),
        'Tim Indonesia \u2013 Al-Ula \u201926',
      );
      expect(unescapeHtml('It&#039;s ready'), "It's ready");
    });

    test('decodes hexadecimal numeric entities', () {
      expect(
        unescapeHtml('A &#x2013; B &#X2014; C'),
        'A \u2013 B \u2014 C',
      );
    });

    test('decodes common named HTML entities', () {
      expect(
        unescapeHtml('Fish &amp; Chips &mdash; &ldquo;Fresh&rdquo; &hellip;'),
        'Fish & Chips \u2014 \u201CFresh\u201D \u2026',
      );
    });

    test('does not double-decode ampersand-escaped entities', () {
      expect(unescapeHtml('&amp;#8211;'), '&#8211;');
      expect(unescapeHtml('&amp;lt;b&amp;gt;'), '&lt;b&gt;');
    });

    test('preserves unknown or invalid entities safely', () {
      expect(unescapeHtml('&unknownentity; &#99999999; &#55296;'),
          '&unknownentity; &#99999999; &#55296;');
    });
  });

  group('ArticleModel.fromJson HTML decoding', () {
    test('decodes HTML entities in title, excerpt, and category', () {
      final model = ArticleModel.fromJson({
        'id': 1,
        'title': 'Tim Indonesia &#8211; Al-Ula &amp; Kejuaraan',
        'excerpt': 'Ringkasan &#8220;resmi&#8221;&hellip;',
        'category': 'Berita &amp; Info',
      });

      expect(model.title, 'Tim Indonesia \u2013 Al-Ula & Kejuaraan');
      expect(model.excerpt, 'Ringkasan \u201Cresmi\u201D\u2026');
      expect(model.category, 'Berita & Info');
    });
  });
}
