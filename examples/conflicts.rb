# frozen_string_literal: true

require_relative "review"

if $PROGRAM_NAME == __FILE__
  world = ReviewDemo.new_world
  world[:latte].assert_type!(:DairyFree)
  before = world.reason
  world[:latte].ingredients = [:milk]

  begin
    world.reason
  rescue Onto::InconsistencyError => error
    if ARGV.include?("--mermaid")
      conflict = error.conflicts.find { |item| item.subject == :latte && item.kind == :requirement }
      puts conflict.to_mermaid
      exit
    end

    error.conflicts.each do |conflict|
      puts "#{conflict.subject}  #{conflict.kind}"
      puts conflict.to_text
    end
  end

  # 牛乳を含む商品から誤った明示型を取り消し、現在の材料で再判定する。
  world[:latte].retract_type!(:DairyFree)
  after = world.reason
  puts "変更後の判定  #{after.classify(:latte, :DairyFree)}"
  puts "変更後の注文  #{after[:order].review_notice}"
  puts "変更前の表示  #{before[:latte].dairy_free_badge}"
end
