// While a new version goes up, a file of it can be missing for a moment. The page is then loaded again by itself, each
// time a little later, until all of it is there or that has been tried four times. Says whether it will be.
function missed() {
  try {
    const n = +(sessionStorage.missed ?? 0)
    if (n > 3) return false
    sessionStorage.missed = n + 1
    setTimeout(() => location.reload(), [1000, 3000, 8000, 15000][n])
    return true
  } catch { return false }
}
function complete() { try { delete sessionStorage.missed } catch {} }
