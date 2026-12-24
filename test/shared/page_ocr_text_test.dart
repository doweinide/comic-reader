import 'package:flutter_starter/shared/utils/page_ocr_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OCR and literal queries share simplified characters and phrases', () {
    const traditional = '  車站裡的鐘聲響起，乾杯後才瞭\n解乾坤。 Hello  World ';
    const simplified = '车站里的钟声响起，干杯后才了解乾坤。 Hello World';
    expect(normalizePageOcrText(traditional), simplified);
    expect(normalizePageOcrText(simplified), simplified);
    expect(pageOcrDisplayText(traditional), contains('乾杯後才瞭解乾坤'));
    expect(normalizePageOcrText('頭髮與發明'), '头发与发明');
  });

  test(
    'Taiwan dialogue, literary nouns and isolated characters stay searchable',
    () {
      for (final (source, expected) in [
        ('看著你！別著急，睡著了就等著。', '看着你！别着急，睡着了就等着。'),
        ('這位著名作家的原著和著作都很顯著', '这位著名作家的原著和著作都很显著'),
      ]) {
        expect(normalizePageOcrText(source), expected);
        expect(normalizePageOcrText(expected), expected);
      }
      for (final (text, term, originalMatch) in [
        ('乾坤', '乾', '乾'),
        ('著作', '著', '著'),
        ('喜歡妳', '你', '妳'),
        ('瞭望臺', '瞭望台', '瞭望臺'),
        ('我等著妳', '等着你', '等著妳'),
      ]) {
        final normalizedTerm = normalizePageOcrText(term);
        final simplified = normalizePageOcrText(text);
        expect(
          pageOcrSearchKey(simplified),
          contains(pageOcrSearchKey(normalizedTerm)),
        );
        final match = findPageOcrMatch(
          text,
          pageOcrMatchPattern(normalizedTerm),
          simplifiedText: simplified,
        )!;
        expect(text.substring(match.start, match.end), originalMatch);
      }
    },
  );

  test(
    'highlight offsets refer to original glyphs across astral conversions',
    () {
      const original = '😊嗰段對白：漫畫裡的嗰個字';
      for (final (term, expected) in [('对白', '對白'), ('漫画里的𠮶个字', '漫畫裡的嗰個字')]) {
        final match = findPageOcrMatch(original, pageOcrMatchPattern(term))!;
        expect(original.substring(match.start, match.end), expected);
      }
      expect(findPageOcrMatch(original, pageOcrMatchPattern('空白')), isNull);
    },
  );

  test('全半角问叹号高亮按原文和完整匹配范围展示', () {
    const text = '😊原諒妳個頭啊!! 是嗎？！';
    for (final (query, display) in [
      ('原谅你个头啊！！', '原諒妳個頭啊!!'),
      ('是吗?!', '是嗎？！'),
    ]) {
      final match = findPageOcrMatch(
        text,
        pageOcrMatchPattern(normalizePageOcrText(query)),
      )!;
      expect(text.substring(match.start, match.end), display);
    }
    expect(findPageOcrMatch(text, pageOcrMatchPattern('是吗!?')), isNull);
  });

  test('全文高亮保留跨行、繁体和重复命中的原始范围', () {
    const text = '  😊嗰\n段／嗰段。Hello\n  WORLD，hello world ';
    List<String> matched(String query) => findPageOcrMatches(
      text,
      pageOcrMatchPattern(normalizePageOcrText(query)),
    ).map((match) => text.substring(match.start, match.end)).toList();

    expect(matched('𠮶段'), ['嗰\n段', '嗰段']);
    expect(matched('hello world'), ['Hello\n  WORLD', 'hello world']);
    expect(matched('没有匹配'), isEmpty);
  });
}
