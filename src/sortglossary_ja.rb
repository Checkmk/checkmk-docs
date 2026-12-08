require 'nokogiri'
require 'sort_kana_jisx4061'

# Sorts the Japanese glossary (glossar.html) in JIS X 4061 order.
# Supports both layouts:
#  - current: one div.sect1 per term, with <h2 id="heading_...">
#  - old:     div.sect3 terms (h4) inside one div.sect2

# Readings for terms starting with kanji. DeepL output has no <ruby>, so
# without these, kanji terms would be sorted by code point at the end.
# Add a line here when a new kanji term appears in the glossary.
READINGS = {
  '一元的なセットアップによる分散監視' => 'いちげんてきなせっとあっぷによるぶんさんかんし',
  '仮想アプライアンス'               => 'かそうあぷらいあんす',
  '保留中の変更をアクティブにする'   => 'ほりゅうちゅうのへんこうをあくてぃぶにする',
  '分散監視'                         => 'ぶんさんかんし',
  '実験的機能'                       => 'じっけんてききのう',
  '期間'                             => 'きかん',
  '物理アプライアンス'               => 'ぶつりあぷらいあんす',
  '監視環境'                         => 'かんしかんきょう',
  '設定ディレクトリ'                 => 'せっていでぃれくとり',
  '設定環境'                         => 'せっていかんきょう',
  '通知'                             => 'つうち',
  '連絡先'                           => 'れんらくさき',
}

# Kana reading (furigana or READINGS) if available, otherwise the heading text
def sort_key(entry, htag)
  h = entry.at_css(htag)
  return '' if h.nil?
  rt = h.at_css('ruby rt')
  return rt.text.strip if rt
  # strip a possible section number such as "12. "
  text = h.text.strip.sub(/\A\d+(\.\d+)*\.?\s+/, '')
  key = READINGS[text]
  if key.nil? && text.match?(/\A\p{Han}/)
    puts "Warning: no reading for kanji term '#{text}', add it to READINGS."
  end
  (key || text).to_s
end

# All IDs a TOC link may point to: the heading ID and the hidden anchor inside it
def entry_ids(entry, htag)
  h = entry.at_css(htag)
  return [] if h.nil?
  ([h['id']] + h.css('[id]').map { |n| n['id'] }).compact
end

input_file  = ARGV[0] || 'glossary_unsorted_ja.html'
output_file = ARGV[1] || 'glossary_sorted_ja.html'

doc = Nokogiri::HTML(File.read(input_file), nil, 'UTF-8')

# --- Part 1: find and sort the term entries ---

entries = doc.xpath('//div[contains(concat(" ",normalize-space(@class)," ")," sect1 ")][h2[starts-with(@id,"heading_")]]')
puts "Debug: #{doc.css('div.sect1').size} div.sect1, #{doc.css('h2[id^=heading_]').size} h2#heading_*" if entries.size < 10
htag = 'h2'
toc_level = 'sectlevel1'

if entries.size < 10
  # Old layout: sect3 entries inside the sect2 with the most of them
  parent = doc.css('div.sect2').max_by { |d| d.xpath('./div[contains(@class,"sect3")]').size }
  entries = parent ? parent.xpath('./div[contains(@class,"sect3")]') : []
  htag = 'h4'
  toc_level = 'sectlevel2'
  puts 'Using old layout (sect3 entries).'
else
  puts 'Using current layout (sect1 entries).'
end

if entries.size < 10
  puts "Glossary entries not found (#{entries.size} found)."
  exit 1
end

parent = entries.first.parent
unless entries.all? { |e| e.parent == parent }
  puts 'Entries do not share the same parent, aborting.'
  exit 1
end
puts "Number of entries found: #{entries.size}"

# Keep the position: insert sorted entries where the block of entries was
anchor_node = entries.last.next_sibling
sorted = sort_kana_jisx4061_by(entries.to_a) { |e| sort_key(e, htag) }
entries.each(&:remove)
sorted.each do |e|
  anchor_node ? anchor_node.add_previous_sibling(e) : parent.add_child(e)
end
puts 'Main entries sorted using JIS X 4061.'

# --- Part 2: sort the table of contents of the page ---

toc_div = doc.at_css('div#toc')
if toc_div.nil?
  puts 'TOC not found, saving without sorting TOC.'
else
  order = {}
  sorted.each_with_index { |e, i| entry_ids(e, htag).each { |id| order[id] = i } }
  ids = order.keys
  # TOC list that links to the most entries
  toc_ul = toc_div.css('ul').max_by do |ul|
    ul.xpath('./li/a').count { |a| ids.include?(a['href'].to_s.sub('#', '')) }
  end
  if toc_ul.nil?
    puts 'TOC entries list not found, saving without sorting TOC.'
  else
    items = toc_ul.xpath('./li')
    sorted_items = items.sort_by do |li|
      href = li.at_css('a')&.[]('href').to_s.sub('#', '')
      order.fetch(href, sorted.size)
    end
    items.each(&:remove)
    sorted_items.each { |li| toc_ul.add_child(li) }
    puts "TOC sorted (#{items.size} items, level #{toc_level})."
  end
end

File.write(output_file, doc.to_html)
puts "Sorted Japanese glossary saved to #{output_file}"
