local pages = {
  ['README.md'] = 'index.html',
  ['../README.md'] = 'index.html',
  ['SECURITY.md'] = 'security.html',
  ['../SECURITY.md'] = 'security.html',
  ['docs/compatibility.md'] = 'compatibility.html',
  ['compatibility.md'] = 'compatibility.html',
  ['docs/providers.md'] = 'providers.html',
  ['providers.md'] = 'providers.html',
}
local repo = 'https://github.com/grintzdel/apps-in-drive/blob/main/'

function Link(el)
  local target, anchor = el.target:match('^([^#]*)(#?.*)$')
  if target == '' or target:match('^%a[%w+.-]*:') then
    return el
  end
  if pages[target] then
    el.target = pages[target] .. anchor
  else
    el.target = repo .. target:gsub('^%.%./', '') .. anchor
  end
  return el
end
