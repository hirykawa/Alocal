// Only return argv that can be executed directly. Never pass automatic requests to zsh.
const presets = new Map([
  ['pwd', ['/bin/pwd']],
  ['sw_vers', ['/usr/bin/sw_vers']],
  ['df -h /', ['/bin/df','-h','/']],
  ['whoami', ['/usr/bin/whoami']],
  ['uname -m', ['/usr/bin/uname','-m']]
])

export function automaticCommand(command, approved = []) {
  if (!Array.isArray(approved) || /[\r\n]/.test(command)) return null
  const line = command.trim()
  if (approved.includes(line) && presets.has(line)) return [...presets.get(line)]
  if (!approved.includes('curl')) return null
  const match = /^(?:\/usr\/bin\/)?curl +((?:(?:-[fsSLI]+|--(?:fail|silent|show-error|location|head)|--max-time +[1-9][0-9]?) +)*)(["']?)(https:\/\/[^\s"'\\$`<>|;{}]+)\2$/.exec(line)
  if (!match || (!match[2] && match[3].includes('&'))) return null
  let url
  try { url = new URL(match[3]) } catch { return null }
  if (url.username || url.password || url.port || !/^[a-z0-9.-]+\.[a-z]{2,}$/.test(url.hostname)
      || /\.(localhost|internal|local|lan|home|arpa)$/.test(url.hostname)) return null
  const opts = match[1].trim().split(/ +/).filter(Boolean)
  const limit = opts.lastIndexOf('--max-time')
  if (limit >= 0 && Number(opts[limit+1]) > 30) return null
  return ['/usr/bin/curl','-q','--globoff','--proto','=https','--proto-redir','=https',
          '--max-redirs','4','--max-time','30',...opts,'--',url.href]
}
