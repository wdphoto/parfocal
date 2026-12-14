-- Mac calibration, in terminal rows. All timer intervals are seconds except delay_ms.
local policy = {
  share = .80, minimum_rows = 6,
  dense_count = 4, dense_share = .90, dense_rows = 3,
  chrome = 4, compact_chrome = 3, tolerance = 2, dense_tolerance = 3,
  reflow_delta = 2, reflow_delay = .24, delay_ms = 12,
  burst_count = 8, burst_delay = .16, disconnect_delay = .05,
  retries = 3, retry_delay = .012,
  size_retries = 5, size_delay = .08, max_size_delay = .48,
}

-- Dense sizing is opt-in outside the default discovery profile.
function policy.sizing(count, discover, share, minimum, dense)
  if count >= policy.dense_count then
    if dense then return policy.dense_share, dense end
    if discover and minimum == policy.minimum_rows then
      return policy.dense_share, policy.dense_rows
    end
  end
  return share, minimum
end

return policy
