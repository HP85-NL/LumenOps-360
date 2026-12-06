{#
    Converts a KPI value to 0–100 points on a fixed linear scale.
    zero_at = value that scores 0, full_at = value that scores 100.
    Works in both directions (higher-is-better and lower-is-better)
    and clamps results outside the range.
#}
{% macro score_linear(value, zero_at, full_at) %}
    greatest(0, least(100,
        100.0 * (({{ value }}) - ({{ zero_at }})) / (({{ full_at }}) - ({{ zero_at }}))
    ))
{% endmacro %}
