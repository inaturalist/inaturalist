# frozen_string_literal: true

class RemoveVoteSumsFromExemplarIdentificationScores < ActiveRecord::Migration[6.1]
  def change
    remove_column :exemplar_identification_scores, :self_contained_vote_sum, :integer, limit: 2
    remove_column :exemplar_identification_scores, :readability_vote_sum, :integer, limit: 2
    remove_column :exemplar_identification_scores, :id_help_vote_sum, :integer, limit: 2
    remove_column :exemplar_identification_scores, :cool_fact_vote_sum, :integer, limit: 2
    remove_column :exemplar_identification_scores, :raw_votes, :json
  end
end
