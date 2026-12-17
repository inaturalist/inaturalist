# frozen_string_literal: true

# Scores of an exemplar identification's body, and where it stands in the
# scoring run. One row per exemplar identification.
class ExemplarIdentificationScore < ApplicationRecord
  belongs_to :exemplar_identification

  PENDING = "pending"
  ON_HOLD = "on_hold"
  SUBMITTED = "submitted"
  SCORED = "scored"
  FAILED = "failed"
  FILTERED_UNCERTAIN = "filtered_uncertain"
  FILTERED_NO_VALUE = "filtered_no_value"
  SKIPPED_SHORT = "skipped_short"
  # Only set by the initial run (July 2026), which skipped bodies whose text
  # appeared on 10 or more taxa. Later runs don't check for duplicates
  SKIPPED_DUPLICATE = "skipped_duplicate"
  STATUSES = [
    PENDING,
    ON_HOLD,
    SUBMITTED,
    SCORED,
    FAILED,
    FILTERED_UNCERTAIN,
    FILTERED_NO_VALUE,
    SKIPPED_SHORT,
    SKIPPED_DUPLICATE
  ].freeze

  # Set when the body is mostly written in another language than English
  NON_ENGLISH_FLAG = "non_english"

  RESULT_ATTRIBUTES = %w(
    self_contained_score
    readability_score
    id_help_score
    cool_fact_score
    filter_model
    score_model
    prompt_version
    scored_at
  ).freeze

  # Each axis score goes from 0 to 3
  MAX_AXIS_SCORE = 3
  COOL_FACT_BONUS = 1.5
  # Rollups at or below ROLLUP_FLOOR normalize to 0, and ROLLUP_FLOOR +
  # ROLLUP_RANGE to 1
  ROLLUP_FLOOR = 3
  ROLLUP_RANGE = 7.5

  validates :status, inclusion: { in: STATUSES }

  # id_help + readability + self_contained, plus a bonus when a cool fact
  # also helps with the ID. From 0 to 10.5, nil unless scored
  def rollup
    return unless status == SCORED

    axes = [id_help_score, readability_score, self_contained_score, cool_fact_score]
    return if axes.any?( &:nil? )

    id_help_score + readability_score + self_contained_score +
      ( COOL_FACT_BONUS * cool_fact_score * id_help_score / ( MAX_AXIS_SCORE**2 ) )
  end

  def non_english?
    flags.include?( NON_ENGLISH_FLAG )
  end

  # The rollup mapped to [0, 1]. 0 when not scored
  def normalized_score
    value = rollup
    return 0.0 unless value

    ( ( value - ROLLUP_FLOOR ) / ROLLUP_RANGE ).clamp( 0.0, 1.0 )
  end
end
