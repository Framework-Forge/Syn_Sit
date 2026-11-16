-- PR Bridge resolves the server locale and its regional/fallback variants.
SynSitLang=pr_lib.locale(GetCurrentResourceName())
function SynSitText(key,values)return SynSitLang:t(key,values)end
