class SeedStayawakeApp < ActiveRecord::Migration[8.1]
  IMAGE = Rails.root.join('db/data/apps/stayawake.jpg')

  ATTRS = {
    name: 'StayAwake',
    url: 'https://reneweteling.github.io/stayawake/',
    platform: 'macOS',
    tagline_nl: 'Agents blijven werken. Laptop in je tas.',
    tagline_en: 'Agents keep working. Laptop in your bag.',
    description_nl: "StayAwake zit in je menubalk en houdt een dichtgeklapte MacBook wakker op batterij, zodat Claude Code en Codex doorwerken terwijl jij vanaf je telefoon stuurt. Wordt de accu te warm (43 °C), de chip te heet, de batterij lager dan 40% of valt het netwerk weg, dan mag hij slapen. Een kleine helper herstelt de slaapstand als de app crasht. Gratis, getekend en genotariseerd.",
    description_en: "StayAwake sits in your menu bar and keeps a closed MacBook awake on battery, so Claude Code and Codex keep working while you steer from your phone. It lets the Mac sleep when the battery gets too warm (43 °C), the chip runs hot, the battery drops below 40% or the network drops. A small helper restores sleep if the app dies. Free, signed and notarized.",
  }.freeze

  def up
    app = App.find_or_initialize_by(name: ATTRS[:name])
    app.assign_attributes(ATTRS.merge(active: true))
    app.save!
    # Second in the list: right below the featured TidyDrive card.
    app.insert_at(2)
    # CarrierWave stores under the record id, so attach after the first save.
    File.open(IMAGE) { |file| app.update!(image: file) }
  end

  def down
    App.where(name: ATTRS[:name]).destroy_all
  end
end
