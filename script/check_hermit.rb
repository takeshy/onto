# frozen_string_literal: true

require "tmpdir"
require_relative "../examples/cafe"
require_relative "../examples/library"
require_relative "../examples/latte"
require_relative "../examples/origins"
require_relative "../examples/orders"
require_relative "../examples/accounts"
require_relative "../examples/sets"
require_relative "../examples/prices"
require_relative "../examples/service"
require_relative "../examples/tasting"
require_relative "../examples/flights"
require_relative "../examples/roasts"
require_relative "../examples/pantry"
require_relative "../examples/bundles"
require_relative "../examples/review"
require_relative "../examples/picks"
require_relative "../examples/trays"
require_relative "../examples/members"
require_relative "../examples/shifts"
require_relative "../examples/combinations"
require_relative "../examples/timeline"
require_relative "../examples/classification"
require_relative "../examples/forced_values"
require_relative "../examples/party_set"
require_relative "../examples/menu_bounds"
require_relative "../examples/gift_set"
require_relative "../examples/drink_offer"

module HermitComparison
  module_function

  Codes = Onto.define(prefix: "https://example.org/codes#") do
    concept :Item do
      property :code, type: :integer, multiple: true
      property :enabled, type: :boolean, multiple: true
    end
    6.times do |i|
      concept(:"Code#{i}") do
        sub_class_of :Item
        equivalent_to has_value(:code, i)
      end
    end
    concept(:Disabled) { equivalent_to has_value(:enabled, false) }
  end

  def generate_codes(random)
    world = Codes.new_world
    ids = %i[a b c]
    ids.shuffle(random: random).each do |id|
      item = world.individual(id, type: [[], :Item, :Item, :Code0].sample(random: random))
      item.code = (0..5).to_a.sample(random.rand(4), random: random)
      item.enabled = [false, true].sample(random.rand(2), random: random)
      world.assert_not!(id, :code, random.rand(6)) if random.rand(2).zero?
      world.assert_not!(id, :enabled, false) if random.rand(4).zero?
    end
    world.assert_same!(*ids.sample(2, random: random)) if random.rand(3).zero?
    world
  end

  def generate_values(random)
    world = ForcedValuesDemo::Orders.new_world
    %i[aya bob].shuffle(random: random).each { |id| world.individual(id) }
    world.assert_different!(:aya, :bob) if random.rand(2).zero?
    types = %i[Main PaidKnown TwoPrices].select { random.rand(4).positive? }
    order = world.individual(:order, type: [:Order, *types])
    order.buyer = %i[aya bob].sample(random: random) if random.rand(4).positive?
    [false, true].sample(random.rand(2), random: random).each { |v| order.assert_not!(:paid, v) }
    order.assert_not!(:price, random.rand(499..501)) if random.rand(4).positive?
    world
  end

  def party_world(types: [], closed: false, denied: [], buyer: nil, identity: nil, ids: %i[aya bob])
    world = PartySetDemo::Menu.new_world
    ids.each { |id| world.individual(id) }
    order = world.individual(:order, type: [:Order, *types])
    order.items = ids
    order.close_property!(:items) if closed
    denied.each { |id| order.assert_not!(:extras, id) }
    order.buyer = buyer if buyer
    world.assert_different!(:aya, :bob) if identity == :different
    world.assert_same!(:aya, :bob) if identity == :same
    world
  end

  def generate_party(random)
    ids = %i[aya bob].shuffle(random: random)
    types = [[:NeedsExtra], [:NeedsTwo], %i[NeedsDrinks NeedsCake], %i[NeedsDrinks NeedsCake Small],
             %i[NeedsExtra NeedsTwo]].sample(random: random)
    party_world(types: types.shuffle(random: random), closed: random.rand(4).positive?,
                denied: ids.sample(random.rand(3), random: random), buyer: ids.sample(random: random),
                identity: [nil, :same, :different].sample(random: random), ids: ids)
  end

  def offer_world(types, item = nil)
    world = DrinkOfferDemo::Shop.new_world
    world.individual(:order, type: types)
    world.individual(:x, type: Array(item))
    world
  end

  def generate_offer(random)
    types = [[], [:TwoPaidDrinks], %i[TwoPaidDrinks MaxTwoDrinks], [:FreeDrink]].sample(random: random)
    types += [[], [:FreeDrink], [:MaxTwoDrinks], [:NoFreeDrink]].sample(random: random)
    world = offer_world(types.uniq.shuffle(random: random), [nil, :Cake, :Drink, :Coffee].sample(random: random))
    order = world[:order]
    prop = %i[items paid gifts beverages].sample(random: random)
    order.public_send("#{prop}=", [:x])
    order.assert_not!(:paid, :x) if random.rand(5).zero?
    if random.rand(2).zero?
      world.individual(:y, type: Array([nil, :Drink, :Cake].sample(random: random)))
      order.items = %i[x y].shuffle(random: random)
      case random.rand(3)
      when 0 then world.assert_different!(:x, :y)
      when 1 then world.assert_same!(:x, :y)
      end
    end
    world
  end

  def subset_world(types, item = nil)
    world = GiftSetDemo::Shop.new_world
    world.individual(:x, type: item == :cake ? :Cake : [])
    order = world.individual(:order, type: types)
    order.items = [:x] if item
    order.assert_not!(:paid_items, :x) if item == :denied
    world
  end

  def generate_subsets(random)
    types = [[:TwoPaid], [:TwoSpecials], [:TwoDrinks]].sample(random: random)
    types += [[], [:OneGift], [:OneFeatured]].sample(random: random)
    types += [[], [:MaxTwo], [:MaxThree], [:ExactlyThree]].sample(random: random)
    item = [nil, :items, :items, :denied, :cake].sample(random: random)
    world = subset_world(types.shuffle(random: random), item)
    if item && random.rand(2).zero?
      world.individual(:y)
      world[:order].items = %i[x y].shuffle(random: random)
      case random.rand(3)
      when 0 then world.assert_same!(:x, :y)
      when 1 then world.assert_different!(:x, :y)
      end
    end
    world[:order].close_property!(:items) if random.rand(4).zero?
    world
  end

  def menu_world(types, item = nil)
    world = MenuBoundsDemo::Menu.new_world
    world.individual(:x, type: Array(item))
    world.individual(:order, type: types).items = [:x]
    world
  end

  def generate_menu(random)
    types = [[:TwoDrinks], %i[TwoDrinks WithCake], [:MinThree], %i[MinThree MenuOnly]].sample(random: random)
    types += [[], [:MaxTwo], [:MaxThree], [:OneCake], %i[OneCake OneDrink]].sample(random: random)
    world = menu_world(types.shuffle(random: random), [nil, nil, :Drink, :Cake, :Cup].sample(random: random))
    if random.rand(2).zero?
      world.individual(:y, type: Array([nil, :Drink, :Cake].sample(random: random)))
      world[:order].items = %i[x y].shuffle(random: random)
      case random.rand(3)
      when 0 then world.assert_same!(:x, :y)
      when 1 then world.assert_different!(:x, :y)
      end
    end
    world[:order].close_property!(:items) if random.rand(4).zero?
    world
  end

  # 各問い合わせを明示事実とは別ファイルで渡す。値はタブ・改行を含まない固定の候補。
  def value_queries(name)
    case name
    when /^offer-/
      %i[paid gifts beverages both].map { |prop| [:order, prop, :x] }
    when /^subsets-/
      %i[paid_items specials gifts featured drinks].map { |prop| [:order, prop, :x] }
    when /^party-/
      %i[aya bob].flat_map { |id| [[:order, :extras, id], [:order, :buyer, id], [id, :orders, :order]] }
    when /^values-/
      { paid: [false, true], price: (498..502).to_a, buyer: %i[aya bob], main_buyer: %i[aya bob] }
        .flat_map { |prop, values| values.map { |v| [:order, prop, v] } }
    when /^codes-/
      %i[a b c].flat_map do |id|
        (0..5).map { |v| [id, :code, v] } + [true, false].map { |v| [id, :enabled, v] }
      end
    when /^literal-/
      %w[A B C].map { |v| [:coffee, :label, v] } + [480, 500, 550].map { |v| [:coffee, :price, v] }
    else
      []
    end
  end

  def regression
    world = CafeDemo::CafeOntology.new_world
    world.individual(:latte, type: :DairyFree) { |d| d.ingredients = [:x] }
    world.individual(:x, type: :Ingredient)
    world.individual(:y, type: :Ingredient) do |m|
      m.made_from = [:x]
      m.close_property!(:made_from)
    end
    world
  end

  # 原料、加工品、飲料の順に依存する小さな世界。登録順は毎回入れ替える。
  def generate(random)
    world = CafeDemo::CafeOntology.new_world
    leaves = %i[x a b]
    ids = leaves + %i[y z latte drink]
    ids.shuffle(random: random).each do |id|
      types = case id
              when :latte, :drink then %i[Drink Drink DairyFree]
              when :y, :z then %i[Ingredient Ingredient NonDairyIngredient]
              else %i[Ingredient Plant Dairy CoffeeBean]
              end
      world.individual(id, type: types.sample(random: random))
    end
    %i[y z].each do |id|
      world[id].made_from = leaves.sample(random.rand(4), random: random)
      world[id].close_property!(:made_from) if random.rand(4) < 3
    end
    %i[latte drink].each do |id|
      world[id].ingredients = (leaves + [:y, :z]).sample(random.rand(5), random: random)
      world[id].close_property!(:ingredients) if random.rand(2).zero?
    end
    world.assert_different!(:x, :a) if random.rand(2).zero?
    world
  end

  # 下位プロパティと上位プロパティの混在、対称辺、循環、連鎖と逆辺を検査する。
  def generate_origins(random)
    world = OriginsDemo::Menu.new_world
    ids = %i[a b c d e f]
    ids.shuffle(random: random).each do |id|
      item = world.individual(id, type: id == :f ? :Oat : [])
      %i[main_ingredients ingredients made_from pairs_with source_for].each do |prop|
        next unless random.rand(3).zero?

        item.public_send("#{prop}=", ids.sample(random.rand(1..2), random: random))
      end
    end
    world
  end

  def generate_order(random)
    world = OrdersDemo.new_world
    order = world[:order]
    order.open_property!(:items) if random.rand(2).zero?
    order.items = [:latte, :cake, :online].sample(random.rand(4), random: random)
    order.buyer = [:online] if random.rand(2).zero?
    [:latte, :cake, :online, :store].combination(2) do |left, right|
      world.assert_different!(left, right) if random.rand(4).zero?
    end
    world
  end

  def generate_accounts(random)
    world = AccountsDemo::Shop.new_world
    ids = %i[a b c d e]
    ids.shuffle(random: random).each do |id|
      world.individual(id, type: [:Customer, :Member, :Guest].sample(random: random))
    end
    %i[first second].each do |id|
      world.individual(id, type: :Order).buyer = ids.sample(random.rand(1..2), random: random)
    end
    random.rand(1..3).times { world.assert_same!(*ids.sample(2, random: random)) }
    world.assert_different!(*ids.sample(2, random: random)) if random.rand(2).zero?
    world
  end

  def generate_set(random)
    world = SetsDemo::Menu.new_world
    ids = %i[a b c d]
    (ids + [:set]).shuffle(random: random).each do |id|
      if id == :set
        type = [:SetMenu, :SetMenu, :SingleDrinkSet, :DrinkPair].sample(random: random)
        menu = world.individual(id, type: type)
        menu.items = ids.sample(random.rand(5), random: random)
        menu.close_property!(:items) if random.rand(2).zero?
      else
        world.individual(id, type: [[], :Latte, :Drink, :Dessert].sample(random: random))
      end
    end
    ids.combination(2) { |a, b| world.assert_different!(a, b) if random.rand(3).zero? }
    world.assert_same!(*ids.sample(2, random: random)) if random.rand(4).zero?
    world
  end

  def generate_prices(random)
    world = PricesDemo::Menu.new_world
    %i[a b c].each do |id|
      type = [[], :Product, :BudgetMenu, :FixedOffer, :Cheap, :LunchOffer, :LowPricesOnly].sample(random: random)
      item = world.individual(id, type: type)
      item.price = [-1, 0, 299, 300, 498, 499, 500, 501].sample(random.rand(3), random: random)
      item.label = [nil, "", "茶", "アイス茶", "長い商品名"].sample(random: random)
    end
    world
  end

  def generate_service(random)
    world = ServiceDemo::Cafe.new_world
    %i[a b c].each do |id|
      types = ServiceDemo::Cafe.concepts.keys.sample(random.rand(4), random: random)
      world.individual(id, type: types)
    end
    world.assert_same!(:a, :b) if random.rand(4).zero?
    world
  end

  def generate_tasting(random)
    world = TastingDemo::Menu.new_world
    type = %i[Box TastingBox HasDrinkChoice HasNonCoffee CoffeeFreeBox].sample(random: random)
    box = world.individual(:box, type: type)
    box.items = %i[a b c].sample(random.rand(4), random: random)
    box.close_property!(:items) if random.rand(2).zero?
    %i[a b c].each do |id|
      item = [[], :Drink, :Coffee, :Tea, :Snack, :NoCoffee, :DrinkChoice].sample(random: random)
      world.individual(id, type: item)
    end
    world
  end

  def generate_flight(random)
    world = FlightsDemo::Menu.new_world
    ids = %i[a b c d]
    type = %i[Tray Tray SingleBrew SweetsOnly BrewPair TwoOrMoreBrews TwoNonSweets].sample(random: random)
    tray = world.individual(:tray, type: type)
    tray.items = ids.sample(random.rand(5), random: random)
    tray.close_property!(:items) if random.rand(2).zero?
    ids.shuffle(random: random).each do |id|
      item = [[], :Coffee, :Tea, [:Coffee, :Tea], :Sweet, :Drink].sample(random: random)
      world.individual(id, type: item)
    end
    ids.combination(2) { |a, b| world.assert_different!(a, b) if random.rand(3).zero? }
    world.assert_same!(*ids.sample(2, random: random)) if random.rand(4).zero?
    world
  end

  def generate_roasts(random)
    world = RoastsDemo::Cafe.new_world
    items, beans = %i[latte mocha], %i[a b c]
    type = %i[Order Order LocalOrder AllLocalOrder].sample(random: random)
    order = world.individual(:order, type: type)
    order.items = items.sample(random.rand(3), random: random)
    order.close_property!(:items) if random.rand(2).zero?
    items.shuffle(random: random).each do |id|
      product = world.individual(id)
      product.beans = beans.sample(random.rand(3), random: random)
      product.close_property!(:beans) if random.rand(2).zero?
    end
    beans.each do |id|
      world.individual(id, type: [[], :LocalBean, :ImportedBean].sample(random: random))
    end
    world
  end

  def generate_pantry(random)
    world = PantryDemo::Cafe.new_world
    type = %i[Order Order PlantOption DairyFreeOrder].sample(random: random)
    order = world.individual(:order, type: type)
    order.items = %i[latte tea].sample(random.rand(3), random: random)
    order.close_property!(:items) if random.rand(2).zero?
    %i[latte tea].shuffle(random: random).each do |id|
      item = world.individual(id)
      item.ingredients = %i[x y].sample(random.rand(3), random: random)
      item.close_property!(:ingredients) if random.rand(2).zero?
    end
    %i[x y].each { |id| world.individual(id, type: [[], :Plant, :Dairy].sample(random: random)) }
    world
  end

  def generate_bundles(random)
    world = BundlesDemo::Cafe.new_world
    type = %i[Order Order GroupOrder PairOrder SmallOrder].sample(random: random)
    order = world.individual(:order, type: type)
    order.sets = %i[first second].sample(random.rand(3), random: random)
    order.close_property!(:sets) if random.rand(2).zero?
    values = %i[x y z]
    %i[first second].shuffle(random: random).each do |id|
      item = world.individual(id)
      item.contents = values.sample(random.rand(4), random: random)
      item.close_property!(:contents) if random.rand(2).zero?
    end
    values.each do |id|
      world.individual(id, type: [[], :Drink, :Drink, :Snack].sample(random: random))
    end
    values.combination(2) do |a, b|
      case random.rand(6)
      when 0 then world.assert_same!(a, b)
      when 1, 2, 3 then world.assert_different!(a, b)
      end
    end
    world
  end

  def generate_review(random)
    world = ReviewDemo::Cafe.new_world
    order = world.individual(:order, type: :Order)
    order.items = %i[latte tea].sample(random.rand(3), random: random)
    order.close_property!(:items) if random.rand(2).zero?
    %i[latte tea].shuffle(random: random).each do |id|
      drink = world.individual(id, type: %i[Drink Drink DairyFree].sample(random: random))
      drink.ingredients = %i[x y].sample(random.rand(3), random: random)
      drink.close_property!(:ingredients) if random.rand(2).zero?
    end
    %i[x y].each { |id| world.individual(id, type: [[], :Plant, :Dairy].sample(random: random)) }
    world
  end

  def generate_picks(random)
    world = PicksDemo::Cafe.new_world
    order = world.individual(:order, type: :Order)
    order.items = %i[x y].sample(random.rand(3), random: random)
    order.close_property!(:items) if random.rand(2).zero?
    %i[x y].shuffle(random: random).each do |id|
      types = [[nil, :Coffee, :Tea, :Other].sample(random: random), [nil, :Plain, :Sweet].sample(random: random)].compact
      types << :Pick if random.rand(4).zero?
      world.individual(id, type: types)
    end
    world
  end

  def generate_shifts(random)
    world = ShiftsDemo::Cafe.new_world
    ids = %i[aya kei morning]
    ids.shuffle(random: random).each { |id| world.individual(id, type: :Staff) }
    ids.each do |id|
      %i[mentors replaces can_cover assigned unavailable].each do |prop|
        world[id].public_send("#{prop}=", ids.sample(random: random)) if random.rand(4).zero?
        world.assert_not!(id, prop, ids.sample(random: random)) if random.rand(6).zero?
      end
      world[id].confirmed = random.rand(2).zero?
      world.assert_not!(id, :confirmed, false) if random.rand(6).zero?
    end
    world.assert_same!(*ids.sample(2, random: random)) if random.rand(4).zero?
    world
  end

  def generate_members(random)
    world = MembersDemo::Cafe.new_world
    tokens = %i[first second]
    shops = %i[east west]
    ids = %i[app store web]
    tokens.each { |token| world.individual(token) }
    shops.each { |shop| world.individual(shop, type: :Shop).registry = tokens.sample(random: random) }
    ids.shuffle(random: random).each do |id|
      member = world.individual(id, type: [[], :Member, :Member, :Gold].sample(random: random))
      member.shop = shops.sample(random.rand(1..2), random: random)
      member.number = %w[A B C].sample(random.rand(3), random: random)
    end
    world.assert_different!(*ids.sample(2, random: random)) if random.rand(3).zero?
    world
  end

  def generate_tray(random)
    world = TraysDemo.new_world
    world[:tray].close_property!(:cups) if random.rand(2).zero?
    world.assert_different!(:hot, :iced) if random.rand(2).zero?
    %i[hot iced].each do |id|
      world[id].ingredients = %i[shot1 shot2 milk].sample(random.rand(4), random: random)
      world[id].close_property!(:ingredients) if random.rand(2).zero?
    end
    world
  end

  # 外側の上限から、各参照先の内側の制約が否定される例。
  def denial_cases
    schema = Onto.define(prefix: "https://example.org/limits#") do
      concept :Box do
        property :cups
        property :beans
      end
      concept :Local
      concept(:HasLocal) { equivalent_to some_values_from(:beans, is_a: :Local) }
      concept(:NoLocal) { equivalent_to all_values_from(:beans, not_a: :Local) }
      concept(:Two) { equivalent_to min_cardinality(:beans, 2) }
      concept(:Small) { equivalent_to max_cardinality(:beans, 1) }
      concept(:One) { equivalent_to exact_cardinality(:beans, 1) }
      concept(:NoSome) { sub_class_of max_cardinality(:cups, 0, is_a: some_values_from(:beans, is_a: :Local)) }
      concept(:NoAll) { sub_class_of max_cardinality(:cups, 0, is_a: all_values_from(:beans, not_a: :Local)) }
      concept(:NoMin) { sub_class_of max_cardinality(:cups, 0, is_a: min_cardinality(:beans, 2)) }
      concept(:NoMax) { sub_class_of max_cardinality(:cups, 0, is_a: max_cardinality(:beans, 1)) }
      concept(:NoExact) { sub_class_of max_cardinality(:cups, 0, is_a: exact_cardinality(:beans, 1)) }
    end
    %i[NoSome NoAll NoMin NoMax NoExact].to_h do |type|
      world = schema.new_world
      world.individual(:box, type: type).cups = [:cup]
      world.individual(:cup)
      ["denial-#{type}", world]
    end
  end

  def anonymous_tray
    schema = Onto.define(prefix: "https://example.org/anonymous-tray#") do
      concept :Group do
        property :cups
        property :beans
        sub_class_of min_cardinality(:cups, 2, is_a: min_cardinality(:beans, 2))
      end
      concept(:Limited) { sub_class_of all_values_from(:cups, is_a: max_cardinality(:beans, 2)) }
      concept(:Duo) { equivalent_to min_cardinality(:cups, 2, is_a: exact_cardinality(:beans, 2)) }
      concept(:Trio) { equivalent_to min_cardinality(:cups, 3, is_a: exact_cardinality(:beans, 2)) }
    end
    world = schema.new_world
    world.individual(:g, type: [:Group, :Limited])
    world
  end

  def composition_cases
    schema = Onto.define(prefix: "https://example.org/composition#") do
      concept(:Box) { property :items }
      concept :A
      concept :B
      concept(:C) { disjoint_with :A }
      concept(:Impossible) { equivalent_to intersection_of(:A, :C) }
      concept(:Both) { equivalent_to intersection_of(:A, :B) }
      concept(:Outside) { equivalent_to complement_of(intersection_of(:A, :B)) }
      concept(:Choice) { sub_class_of union_of(:C, intersection_of(:A, :B)) }
      concept(:Pair) { sub_class_of exact_cardinality(:items, 2, is_a: intersection_of(:A, :B)) }
      concept(:None) { sub_class_of max_cardinality(:items, 0, is_a: intersection_of(:A, :B)) }
      concept(:Only) { sub_class_of all_values_from(:items, is_a: intersection_of(:A, :B)) }
    end
    %i[Pair None Only Choice Outside].to_h do |type|
      world = schema.new_world
      x = world.individual(:x, type: :A)
      if %i[Choice Outside].include?(type)
        x.assert_type!(type)
      else
        box = world.individual(:box, type: type)
        box.items = [:x, :y]
        box.close_property!(:items) if type == :Pair
        world.individual(:y)
      end
      ["composition-#{type}", world]
    end
  end

  def selection
    schema = Onto.define(prefix: "https://example.org/selection#") do
      concept(:OtherBox) { equivalent_to all_values_from(:items, is_a: union_of(:A, :B, :C)) }
      concept :Selection do
        property :items, multiple: true
        sub_class_of all_values_from(:items, is_a: union_of(:Child, :B))
      end
      concept(:Child) { sub_class_of :A }
      concept :A
      concept :B
      concept :C
    end
    world = schema.new_world
    world.individual(:source, type: :Selection).items = [:item]
    world.individual(:item)
    world
  end

  # 非所属を比較する対象も、Ruby と HermiT に同じ一覧を渡す。
  def exclusion_types(name)
    return %i[ThreeDrinks NoFreeDrink BeveragesAreDrinks NeedBoth Drink] if name.start_with?("offer-")
    return %i[Large LimitedGift Pair AllDrinks NoGifts] if name.start_with?("subsets-")
    return %i[OnlyDrinks NoCakes LimitedCake Pair OnlyMenu] if name.start_with?("menu-")
    return %i[LargeOrder Small NeedsExtra NeedsTwo BoughtOrder] if name.start_with?("party-")
    return %i[AyaMain BobBuyer Has500 Paid] if name.start_with?("values-")
    return ClassificationDemo::Menu.concepts.keys if name.start_with?("literal-")
    return ShopDemo::Shop.concepts.keys if name.start_with?("timeline-")
    return CombinationDemo::Menu.concepts.keys if name.start_with?("combination-")
    return CafeDemo::CafeOntology.concepts.keys if name.start_with?("negative-type-")
    return Codes.concepts.keys if name.start_with?("codes-")
    return ShiftsDemo::Cafe.concepts.keys if name.start_with?("shifts-")
    return %i[Group Limited Duo Trio] if name == "anonymous-tray"
    return %i[Local HasLocal NoLocal Two Small One NoSome NoAll NoMin NoMax NoExact] if name.start_with?("denial-")
    return TraysDemo::Cafe.concepts.keys if name.start_with?("tray-")
    return %i[A B C Impossible Both Outside Choice Pair None Only] if name.start_with?("composition-")
    return PicksDemo::Cafe.concepts.keys if name.start_with?("picks-")
    return ReviewDemo::Cafe.concepts.keys if name.start_with?("review-")
    return CafeDemo::CafeOntology.concepts.keys if name.start_with?("random-") || name == "regression"
    return ServiceDemo::Cafe.concepts.keys if name.start_with?("service-")
    return %i[Coffee Tea Drink Sweet] if name.start_with?("flight-")
    return PantryDemo::Cafe.concepts.keys if name.start_with?("pantry-")
    return BundlesDemo::Cafe.concepts.keys if name.start_with?("bundles-")
    return RoastsDemo::Cafe.concepts.keys if name.start_with?("roasts-")

    []
  end

  def classify(world, exclusions: [], queries: [])
    snap = world.reason
    raise "Turtle differs from original facts" unless snap.to_turtle == world.to_turtle

    rows = snap.types_map.flat_map { |id, types| types.map { |type| "#{id} #{type}" } }
    queries.each do |id, prop, value|
      rows << "value #{id} #{prop} #{value} #{snap.classify_value(id, prop, value)}"
    end
    unless exclusions.empty?
      snap.records.each_key do |id|
        exclusions.each { |type| rows << "#{id} not #{type}" if snap.classify(id, type) == :refuted }
      end
    end
    snap.identity_pairs.each { |a, b| rows << "#{a} sameAs #{b}" }
    snap.schema.properties.each do |prop, spec|
      next unless spec.object?

      snap.records.each_key do |id|
        Array(snap.property_value(id, prop)).uniq.each { |target| rows << "#{id} #{prop} #{target}" }
        if snap.schema.equal?(ShiftsDemo::Cafe)
          snap.records.each_key do |target|
            rows << "#{id} not #{prop} #{target}" if snap.classify_value(id, prop, target) == :refuted
          end
        end
      end
    end
    rows.sort
  rescue Onto::InconsistencyError => error
    # HermiT とは整合性を比較する。各反例の出力は Onto 側で別途検査する。
    raise "Missing conflict details" if error.conflicts.empty?
    error.conflicts.each do |conflict|
      raise "Missing evidence" if conflict.evidence.premises.size < 2
      raise "Missing conflict message" unless conflict.to_text.start_with?(conflict.message)
      raise "Missing conflict graph" unless conflict.to_mermaid.include?("e0 --> e1")
    end
    ["INCONSISTENT"]
  end

  # 語彙を小さく保ち、定義順・境界値・機能性・排他性を別の乱数列で変える。
  def generate_schema(random, index)
    single = random.rand(2).zero?
    disjoint = random.rand(2).zero?
    number = random.rand(2..5)
    price = random.rand(300..700)
    boundary = price + random.rand(-2..2)
    definitions = case index % 3
                  when 0
                    {
                      Product: proc { property :price, type: :integer, domain: :Product, functional: single },
                      Cheap: proc { equivalent_to data_some_values_from(:price, lt: price) },
                      Budget: proc { equivalent_to data_some_values_from(:price, lte: price - 1) },
                      High: proc { equivalent_to data_some_values_from(:price, gte: boundary) },
                      Both: proc { sub_class_of :Cheap; sub_class_of :High }
                    }
                  when 1
                    {
                      Drink: proc { property :item, functional: single },
                      Tea: proc { sub_class_of :Drink; disjoint_with :Coffee if disjoint },
                      Coffee: proc { sub_class_of :Drink },
                      Choice: proc { equivalent_to union_of(:Coffee, :Tea) },
                      TeaOrder: proc { equivalent_to some_values_from(:item, is_a: :Tea) },
                      CoffeeOrder: proc { equivalent_to some_values_from(:item, is_a: :Coffee) },
                      Mix: proc { sub_class_of :TeaOrder; sub_class_of :CoffeeOrder }
                    }
                  else
                    {
                      Basket: proc { property :items },
                      Enough: proc { equivalent_to min_cardinality(:items, number) },
                      Limited: proc { equivalent_to max_cardinality(:items, number) },
                      Exact: proc { equivalent_to exact_cardinality(:items, number) },
                      Bounds: proc { equivalent_to intersection_of(:Enough, :Limited) },
                      Extra: proc { sub_class_of min_cardinality(:items, number + 1) }
                    }
                  end
    Onto.define(prefix: "https://example.org/generated#") do
      definitions.keys.shuffle(random: random).each { |name| concept(name, &definitions.fetch(name)) }
    end
  end

  def classify_schema(schema, probes: true)
    taxonomy = schema.taxonomy
    rows = taxonomy.unsatisfiable_concepts.map { |type| "#{type} empty" }
    schema.concepts.keys.permutation(2) do |a, b|
      rows << "#{a} sub #{b}" if taxonomy.subsumption(a, b) == :entailed
      rows << "#{a} disjoint #{b}" if a < b && taxonomy.disjointness(a, b) == :entailed
    end
    return rows.sort unless probes

    # 同じ型を一つだけ持つ個体を独立した World に置き、スキーマの帰結と照合する。
    schema.concepts.each_key do |child|
      world = schema.new_world
      world.individual(:probe, type: child)
      begin
        snapshot = world.reason
      rescue Onto::InconsistencyError
        rows << "probe #{child} unexpected conflict" unless taxonomy.explain_unsatisfiable(child)
        next
      end
      rows << "probe #{child} expected conflict" if taxonomy.explain_unsatisfiable(child)
      schema.concepts.each_key do |parent|
        expected = if taxonomy.subsumption(child, parent) == :entailed
                     :entailed
                   elsif taxonomy.disjointness(child, parent) == :entailed
                     :refuted
                   else
                     :unknown
                   end
        actual = snapshot.classify(:probe, parent)
        rows << "probe #{child} #{parent} #{actual} expected #{expected}" if actual != expected
      end
    end
    rows.sort
  end

  def run_hermit(dir)
    mvn = Gem.win_platform? ? "mvn.cmd" : "mvn"
    pom = File.expand_path("../test/hermit/pom.xml", __dir__)
    system({ "ONTO_HERMIT_DIR" => dir }, mvn, "-B", "-ntp", "-q", "-f", pom, "compile", "exec:java", exception: true)
  end

  def run(seed, count)
    raise ArgumentError, "COUNT must be positive" unless count.positive?

    random = Random.new(seed)
    cases = { "regression" => regression }
    cases["offer-empty"] = offer_world([:NeedBoth])
    cases["offer-sum"] = offer_world(%i[TwoPaidDrinks FreeDrink])
    cases["offer-conflict"] = offer_world(%i[TwoPaidDrinks FreeDrink MaxTwoDrinks])
    cases["offer-no-free"] = offer_world(%i[TwoPaidDrinks MaxTwoDrinks])
    cases["offer-range"] = offer_world([:Order])
    denied = cases["offer-denied"] = offer_world(%i[TwoPaidDrinks MaxTwoDrinks])
    denied[:order].items = [:x]
    denied.assert_not!(:order, :paid, :x)
    forced = cases["offer-forced"] = offer_world(%i[TwoPaidDrinks MaxTwoDrinks], :Coffee)
    forced[:order].items = [:x]
    offers = Random.new(seed)
    count.times { |i| cases["offer-#{i}"] = generate_offer(offers) }
    cases["subsets-sum"] = subset_world(%i[TwoPaid OneGift])
    cases["subsets-conflict"] = subset_world(%i[TwoPaid OneGift MaxTwo])
    cases["subsets-overlap"] = subset_world(%i[TwoPaid OneFeatured])
    cases["subsets-remaining"] = subset_world(%i[TwoPaid MaxThree])
    cases["subsets-full"] = subset_world(%i[TwoPaid MaxTwo], :items)
    cases["subsets-denied"] = subset_world(%i[TwoPaid MaxTwo], :denied)
    cases["subsets-room"] = subset_world(%i[TwoPaid MaxThree], :items)
    cases["subsets-split"] = subset_world(%i[TwoPaid OneGift MaxThree], :denied)
    cases["subsets-range"] = subset_world([:TwoDrinks])
    cases["subsets-typed-full"] = subset_world(%i[TwoDrinks MaxTwo], :items)
    cases["subsets-cake"] = subset_world(%i[TwoDrinks MaxTwo], :cake)
    subsets = Random.new(seed)
    count.times { |i| cases["subsets-#{i}"] = generate_subsets(subsets) }
    cases["menu-full"] = menu_world(%i[TwoDrinks MaxTwo])
    cases["menu-conflict"] = menu_world(%i[TwoDrinks MaxTwo], :Cake)
    cases["menu-room"] = menu_world(%i[TwoDrinks MaxThree])
    cases["menu-remainder"] = menu_world(%i[MenuOnly MinThree OneCake])
    cases["menu-shortage"] = menu_world(%i[MenuOnly MinThree OneCake OneDrink])
    cases["menu-uncovered"] = menu_world(%i[MinThree OneCake])
    cases["menu-filled"] = menu_world(%i[TwoDrinks WithCake MaxThree])
    cases["menu-cup"] = menu_world(%i[TwoDrinks WithCake MaxThree], :Cup)
    cases["menu-open"] = menu_world([:TwoDrinks])
    menus = Random.new(seed)
    count.times { |i| cases["menu-#{i}"] = generate_menu(menus) }
    cases["party-denied"] = party_world(types: [:NeedsExtra], closed: true, denied: %i[aya bob])
    cases["party-one"] = party_world(types: [:NeedsExtra], closed: true, denied: [:aya])
    cases["party-open"] = party_world(types: [:NeedsExtra], denied: [:aya])
    cases["party-two"] = party_world(types: [:NeedsTwo], closed: true)
    cases["party-sum"] = party_world(types: %i[NeedsDrinks NeedsCake])
    cases["party-limit"] = party_world(types: %i[NeedsDrinks NeedsCake Small])
    cases["party-inverse"] = party_world(buyer: :aya, identity: :different)
    cases["party-unknown"] = party_world(buyer: :aya)
    parties = Random.new(seed)
    count.times { |i| cases["party-#{i}"] = generate_party(parties) }
    cases["values-required"] = ForcedValuesDemo.world
    cases["values-unknown"] = ForcedValuesDemo.world
    cases["values-unknown"].retract_different!(:aya, :bob)
    cases["values-unknown"].retract_not!(:order, :paid, false)
    cases["values-unknown"].retract_not!(:order, :price, 501)
    cases["values-conflict"] = ForcedValuesDemo.world
    cases["values-conflict"].assert_not!(:order, :paid, true)
    values = Random.new(seed)
    count.times { |i| cases["values-#{i}"] = generate_values(values) }
    cases["schema-classes"] = ClassificationDemo::Menu.new_world
    schemas = Random.new(seed)
    count.times { |i| cases["schema-#{i}"] = generate_schema(schemas, i).new_world }
    { low: [480, ["A", "A"]], high: [550, ["A", "B"]], conflict: [[480, 550], []] }.each do |key, (price, labels)|
      w = cases["literal-#{key}"] = ClassificationDemo::Menu.new_world
      w.individual(:coffee) { |item| item.price = price; item.label = labels }
    end
    # OWL-Time の履歴から Onto が選んだ明示事実に対して、各時点の OWL 帰結を比較する。
    timeline = TimelineDemo.build
    date = TimelineDemo::ChangeDate
    cases["timeline-member"] = timeline.world_at(at: date - 1)
    cases["timeline-expired"] = timeline.world_at(at: date)
    timeline.assert_not_type(:aya, :Member, valid_from: date - 1)
    cases["timeline-conflict"] = timeline.world_at(at: date - 1)
    cases["timeline-denied"] = timeline.world_at(at: date)
    cases["combination-direct"] = CombinationDemo.world
    %w[open decided conflict].each do |mode|
      w = CombinationDemo::Menu.new_world
      w.individual(:x, type: :Special)
      w.assert_not_type!(:x, :Seasonal) unless mode == "open"
      w[:x].assert_type!(:Plain) if mode == "conflict"
      cases["combination-#{mode}"] = w
    end
    w = CombinationDemo::Menu.new_world
    w.individual(:d, type: [:Plain, :Choice]).items = [:bean]
    w.individual(:bean)
    w.assert_not_type!(:d, :Seasonal)
    cases["combination-universal"] = w
    %w[open closed conflict].each do |state|
      world = CafeDemo::CafeOntology.new_world
      latte = world.individual(:latte, type: :Drink)
      latte.ingredients = [:x]
      latte.close_property!(:ingredients) unless state == "open"
      world.individual(:x, type: state == "conflict" ? :Dairy : :Ingredient)
      world.individual(:alias_x).assert_not_type!(:Dairy)
      world.assert_same!(:x, :alias_x)
      cases["negative-type-#{state}"] = world
    end
    conflict = regression
    conflict[:x].assert_type!(:Dairy)
    cases["conflict"] = conflict
    cases["book-list"] = LibraryDemo.new_world
    cases["book-list-without-witness"] = LibraryDemo.new_world
    cases["book-list-without-witness"][:books].items = []
    cases["book-list-conflict"] = LibraryDemo.new_world
    cases["book-list-conflict"][:work].assert_type!(:Film)
    cases["house-latte"] = LatteDemo.new_world
    cases["latte-no-named-shot"] = LatteDemo.new_world
    cases["latte-no-named-shot"][:special].retract_type!(:HouseLatte)
    cases["latte-no-named-shot"][:special].assert_type!(:Latte)
    cases["latte-closed-empty"] = LatteDemo.new_world
    cases["latte-closed-empty"][:special].close_property!(:ingredients)
    cases["origins"] = OriginsDemo.new_world
    cases["origins-closed-empty"] = OriginsDemo.new_world
    cases["origins-closed-empty"][:latte].close_property!(:ingredients)
    # 非決定的な候補の同一視は、商品の会員資格を含意しない。
    order = OrdersDemo.new_world
    order[:order].open_property!(:items)
    order[:order].items = [:latte, :cake, :online]
    order.assert_different!(:cake, :latte)
    order.assert_different!(:cake, :store)
    cases["order-membership"] = order
    cases["order-pair"] = OrdersDemo.new_world
    cases["order-pair"].assert_different!(:latte, :cake)
    cases["order-conflict"] = OrdersDemo.new_world
    cases["order-conflict"].assert_different!(:online, :store)
    cases["accounts"] = AccountsDemo.new_world
    cases["accounts-retracted"] = AccountsDemo.new_world
    cases["accounts-retracted"].retract_same!(:store, :app)
    cases["accounts-conflict"] = AccountsDemo.new_world
    cases["accounts-conflict"].assert_different!(:online, :store)
    mixed = AccountsDemo.new_world
    mixed.retract_same!(:online, :app)
    mixed[:receipt].buyer = [:store, :online]
    cases["accounts-functional"] = mixed
    cases["sets-open"] = SetsDemo.new_world
    cases["sets-closed"] = SetsDemo.new_world
    cases["sets-closed"][:set].close_property!(:items)
    cases["sets-conflict"] = SetsDemo.new_world
    cases["sets-conflict"][:set].assert_type!(:SingleDrinkSet)
    forced = SetsDemo.new_world
    forced[:set].assert_type!(:DrinkPair)
    forced[:set].close_property!(:items)
    forced[:latte].retract_type!(:Latte)
    forced[:tea].retract_type!(:Drink)
    forced.retract_different!(:latte, :tea)
    cases["sets-forced"] = forced
    common = SetsDemo.new_world
    common[:set].assert_type!(:DrinkPair)
    common[:tea].assert_type!(:Latte)
    common[:cake].retract_type!(:Dessert)
    common[:cake].assert_type!(:Drink)
    cases["sets-common-type"] = common
    cases["sets-forced-identity"] = common.dup
    cases["sets-forced-identity"].assert_different!(:cake, :tea)
    cases["prices"] = PricesDemo.new_world
    cases["prices-conflict"] = PricesDemo.new_world
    cases["prices-conflict"][:latte].assert_type!(:BudgetMenu)
    cases["prices-existence"] = PricesDemo::Menu.new_world
    cases["prices-existence"].individual(:a, type: :LunchOffer)
    cases["prices-existence"].individual(:b, type: :BudgetMenu)
    cases["service-open"] = ServiceDemo.new_world
    cases["service-forced"] = ServiceDemo.new_world
    cases["service-forced"][:coffee].assert_type!(:NotDineIn)
    cases["service-conflict"] = ServiceDemo.new_world
    cases["service-conflict"][:coffee].assert_type!(:OutsideCafe)
    cases["tasting-open"] = TastingDemo.new_world
    cases["tasting-tea"] = TastingDemo.new_world
    cases["tasting-tea"][:sample].assert_type!(:NoCoffee)
    cases["tasting-conflict"] = TastingDemo.new_world
    cases["tasting-conflict"][:sample].assert_type!(:Snack)
    cases["tasting-unnamed"] = TastingDemo::Menu.new_world
    cases["tasting-unnamed"].individual(:a, type: [:HasDrinkChoice, :CoffeeFreeBox])
    cases["tasting-unnamed"].individual(:b, type: [:TastingBox, :HasNonCoffee])
    cases["tasting-single"] = TastingDemo::Menu.new_world
    cases["tasting-single"].individual(:sample)
    cases["tasting-single"].individual(:box, type: :HasDrinkChoice) do |box|
      box.items = [:sample]
      box.close_property!(:items)
    end
    cases["flight-overlap"] = FlightsDemo.new_world
    cases["flight-conflict"] = FlightsDemo.new_world
    cases["flight-conflict"][:tray].assert_type!(:SingleBrew)
    cases["flight-forced"] = FlightsDemo::Menu.new_world
    cases["flight-forced"].individual(:tray, type: :BrewPair) do |tray|
      tray.items = [:a, :b]
      tray.close_property!(:items)
    end
    cases["flight-sweets"] = FlightsDemo::Menu.new_world
    cases["flight-sweets"].individual(:tray, type: :SweetsOnly).items = [:a, :b]
    capped = cases["flight-capped"] = FlightsDemo::Menu.new_world
    capped.individual(:tray, type: :SingleBrew).items = [:a, :b]
    capped.individual(:a, type: :Tea)
    capped.individual(:b)
    capped.assert_different!(:a, :b)
    outside = cases["flight-complement"] = FlightsDemo::Menu.new_world
    outside.individual(:tray, type: :TwoNonSweets) do |tray|
      tray.items = [:a, :b]
      tray.close_property!(:items)
    end
    %i[a b].each do |id|
      cases["flight-forced"].individual(id)
      cases["flight-sweets"].individual(id)
      outside.individual(id)
    end
    cases["roasts-open"] = RoastsDemo.new_world
    cases["roasts-closed"] = RoastsDemo.new_world
    cases["roasts-closed"][:order].close_property!(:items)
    forced = cases["roasts-forced"] = RoastsDemo::Cafe.new_world
    forced.individual(:order, type: :LocalOrder) do |order|
      order.items = [:latte]
      order.close_property!(:items)
    end
    forced.individual(:latte) do |item|
      item.beans = [:bean]
      item.close_property!(:beans)
    end
    forced.individual(:bean)
    cases["roasts-conflict"] = forced.dup
    cases["roasts-conflict"][:bean].assert_type!(:ImportedBean)
    unnamed = cases["roasts-unnamed"] = RoastsDemo::Cafe.new_world
    unnamed.individual(:order, type: :AllLocalOrder).items = [:latte]
    unnamed.individual(:latte)
    cases["selection-open"] = selection
    cases["pantry-open"] = PantryDemo.new_world
    menu = cases["pantry-closed"] = PantryDemo.new_world
    menu[:order].close_property!(:items)
    %i[latte tea].each { |id| menu[id].close_property!(:ingredients) }
    option = cases["pantry-unique"] = PantryDemo::Cafe.new_world
    option.individual(:order, type: :PlantOption) do |record|
      record.items = [:tea, :latte]
      record.close_property!(:items)
    end
    option.individual(:tea).ingredients = [:leaf]
    option.individual(:leaf)
    option.individual(:latte).ingredients = [:milk]
    option.individual(:milk, type: :Dairy)
    cases["pantry-conflict"] = option.dup
    cases["pantry-conflict"][:leaf].assert_type!(:Dairy)
    shared = cases["pantry-shared"] = PantryDemo::Cafe.new_world
    shared.individual(:order, type: :PlantOption) do |record|
      record.items = [:latte, :tea]
      record.close_property!(:items)
    end
    shared.individual(:latte).ingredients = [:x, :y]
    shared.individual(:tea).ingredients = [:y, :x]
    shared.individual(:x, type: :Plant)
    shared.individual(:y)
    cases["bundles-open"] = BundlesDemo.new_world
    combo = cases["bundles-pair"] = BundlesDemo.new_world
    combo.assert_different!(:tea, :coffee)
    combo[:combo].close_property!(:contents)
    combo[:order].close_property!(:sets)
    inferred = cases["bundles-forced"] = BundlesDemo::Cafe.new_world
    inferred.individual(:order, type: :PairOrder) do |record|
      record.sets = [:combo]
      record.close_property!(:sets)
    end
    inferred.individual(:combo) do |record|
      record.contents = [:a, :b]
      record.close_property!(:contents)
    end
    inferred.individual(:a)
    inferred.individual(:b)
    cases["bundles-conflict"] = inferred.dup
    cases["bundles-conflict"].assert_same!(:a, :b)
    cases["bundles-anonymous"] = BundlesDemo::Cafe.new_world
    cases["bundles-anonymous"].individual(:order, type: :PairOrder)
    steps = cases["bundles-step"] = BundlesDemo::Cafe.new_world
    steps.individual(:order, type: :GroupOrder) do |record|
      record.sets = [:second, :first]
      record.close_property!(:sets)
    end
    { first: [:y, :z], second: [:x, :z, :y] }.each do |id, contents|
      steps.individual(id) do |record|
        record.contents = contents
        record.close_property!(:contents)
      end
    end
    steps.individual(:x)
    steps.individual(:y, type: :Drink)
    steps.individual(:z, type: :Drink)
    steps.assert_different!(:x, :z)
    cases["review-open"] = ReviewDemo.new_world
    cases["review-milk"] = ReviewDemo.new_world
    cases["review-milk"][:latte].ingredients = [:milk]
    cases["review-conflict"] = cases["review-milk"].dup
    cases["review-conflict"][:latte].assert_type!(:DairyFree)
    closed = cases["review-closed"] = ReviewDemo.new_world
    closed[:latte].close_property!(:ingredients)
    closed[:order].close_property!(:items)
    cases["picks-split"] = PicksDemo.new_world
    cases["picks-plain"] = PicksDemo.new_world
    cases["picks-plain"][:iced].assert_type!(:Plain)
    sweet = cases["picks-sweet"] = PicksDemo.new_world
    sweet[:iced].assert_type!(:Sweet)
    sweet[:order].close_property!(:items)
    cases["picks-conflict"] = sweet.dup
    cases["picks-conflict"][:iced].assert_type!(:Pick)
    cases["picks-anonymous"] = PicksDemo::Cafe.new_world
    cases["picks-anonymous"].individual(:item, type: :Pick)
    cases.merge!(composition_cases)
    cases.merge!(denial_cases)
    cases["anonymous-tray"] = anonymous_tray
    cases["tray-open"] = TraysDemo.new_world
    tray = cases["tray-closed"] = TraysDemo.new_world
    tray.assert_different!(:hot, :iced)
    tray[:tray].close_property!(:cups)
    %i[hot iced].each { |cup| tray[cup].close_property!(:ingredients) }
    cases["tray-conflict"] = tray.dup
    cases["tray-conflict"][:tray].assert_type!(:Light)
    cases["tray-milk"] = tray.dup
    cases["tray-milk"][:iced].ingredients = [:milk]
    required = cases["tray-required"] = TraysDemo::Cafe.new_world
    required.individual(:tray, type: :CoffeePair).cups = [:hot, :iced]
    required[:tray].close_property!(:cups)
    %i[hot iced].each { |cup| required.individual(cup, type: :Cup) }
    cases["tray-limited"] = TraysDemo.new_world
    cases["tray-limited"][:tray].assert_type!(:Light)
    cases["members-shared"] = MembersDemo.new_world
    cases["members-missing"] = MembersDemo.new_world
    cases["members-missing"][:store].number = []
    cases["members-conflict"] = MembersDemo.new_world
    cases["members-conflict"].assert_different!(:app, :store)
    cases["shifts-open"] = ShiftsDemo.new_world
    cases["shifts-conflict"] = ShiftsDemo.new_world
    cases["shifts-conflict"][:aya].assigned = :morning
    cases["shifts-data"] = ShiftsDemo.new_world
    cases["shifts-data"][:aya].confirmed = false
    cases["shifts-data"].assert_not!(:aya, :confirmed, false)
    cases["shifts-empty-asymmetric"] = Onto.define(prefix: "https://example.org/empty#") do
      concept :Node do
        property :p, reflexive: true, sub_property_of: :q
        property :q, asymmetric: true
      end
    end.new_world
    cases["shifts-empty-disjoint"] = Onto.define(prefix: "https://example.org/empty#") do
      concept :Node do
        property :p, reflexive: true, disjoint_with: :q
        property :q, reflexive: true
      end
    end.new_world
    count.times { |i| cases["random-#{i}"] = generate(random) }
    # カフェ用の乱数列を変えず、COUNT を変えても同じ番号の入力が再現できる。
    origins = Random.new(seed)
    count.times { |i| cases["origins-#{i}"] = generate_origins(origins) }
    orders = Random.new(seed)
    count.times { |i| cases["order-#{i}"] = generate_order(orders) }
    accounts = Random.new(seed)
    count.times { |i| cases["accounts-#{i}"] = generate_accounts(accounts) }
    sets = Random.new(seed)
    count.times { |i| cases["sets-#{i}"] = generate_set(sets) }
    prices = Random.new(seed)
    count.times { |i| cases["prices-#{i}"] = generate_prices(prices) }
    service = Random.new(seed)
    count.times { |i| cases["service-#{i}"] = generate_service(service) }
    tasting = Random.new(seed)
    count.times { |i| cases["tasting-#{i}"] = generate_tasting(tasting) }
    flights = Random.new(seed)
    count.times { |i| cases["flight-#{i}"] = generate_flight(flights) }
    roasts = Random.new(seed)
    count.times { |i| cases["roasts-#{i}"] = generate_roasts(roasts) }
    pantry = Random.new(seed)
    count.times { |i| cases["pantry-#{i}"] = generate_pantry(pantry) }
    bundles = Random.new(seed)
    count.times { |i| cases["bundles-#{i}"] = generate_bundles(bundles) }
    review = Random.new(seed)
    count.times { |i| cases["review-#{i}"] = generate_review(review) }
    picks = Random.new(seed)
    count.times { |i| cases["picks-#{i}"] = generate_picks(picks) }
    trays = Random.new(seed)
    count.times { |i| cases["tray-#{i}"] = generate_tray(trays) }
    members = Random.new(seed)
    count.times { |i| cases["members-#{i}"] = generate_members(members) }
    shifts = Random.new(seed)
    count.times { |i| cases["shifts-#{i}"] = generate_shifts(shifts) }
    codes = Random.new(seed)
    count.times { |i| cases["codes-#{i}"] = generate_codes(codes) }

    Dir.mktmpdir("onto-hermit-") do |dir|
      cases.each do |name, world|
        file = File.join(dir, "#{name}.ttl")
        File.binwrite(file, world.to_turtle)
        types = exclusion_types(name)
        File.binwrite("#{file}.exclusions", types.join("\n")) unless types.empty?
        queries = value_queries(name).map do |id, prop, value|
          [world.schema.prefix, id, prop, world.schema.property!(prop).type, value].join("\t")
        end
        File.binwrite("#{file}.values", queries.join("\n")) unless queries.empty?
      end
      run_hermit(dir)

      conflicts = 0
      checked_values = 0
      failures = cases.filter_map do |name, world|
        expected = File.readlines(File.join(dir, "#{name}.ttl.result"), chomp: true, encoding: "UTF-8").sort
        checked_values += expected.count { |row| row.start_with?("value ") }
        actual = if name.start_with?("schema-")
                   classify_schema(world.schema)
                 else
                   classify(world, exclusions: exclusion_types(name), queries: value_queries(name))
                 end
        conflicts += 1 if expected == ["INCONSISTENT"]
        next if actual == expected

        if ENV["VERBOSE"] == "1"
          warn "#{name} #{expected - actual}"
          warn world.to_turtle.lines.grep(/^:(?:x|a|b|y|z|latte|drink) /).reject { |s| s.include?("NamedIndividual") }.join
        end
        "#{name}: HermiT only #{expected - actual}, Onto only #{actual - expected}"
      end
      puts "HermiT seed=#{seed} cafe=#{count} origins=#{count} orders=#{count} accounts=#{count} sets=#{count} " \
           "prices=#{count} service=#{count} tasting=#{count} flights=#{count} roasts=#{count} pantry=#{count} " \
           "bundles=#{count} review=#{count} picks=#{count} trays=#{count} members=#{count} shifts=#{count} " \
           "codes=#{count} schemas=#{count} values=#{count} party=#{count} menu=#{count} subsets=#{count} " \
           "offers=#{count} total=#{cases.size} " \
           "value_checks=#{checked_values} inconsistent=#{conflicts} mismatches=#{failures.size}"
      unless failures.empty?
        warn failures.first(10).join("\n")
        warn cases.fetch(failures.first.split(':').first).to_turtle
        abort "Reproduce: bundle exec rake hermit SEED=#{seed} COUNT=#{count}"
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  HermitComparison.run(Integer(ENV.fetch("SEED", "1729")), Integer(ENV.fetch("COUNT", "64")))
end
