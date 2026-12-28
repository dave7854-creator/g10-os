// The default Supabase ConfirmationURL contains its token hash as the token parameter.
// Never navigate to or log pasted URLs; only verified exact-project hashes reach Auth.
export function parseOperationsMagicLink(input:string):string {
 const url=new URL(input.trim());
 if(url.origin!=='https://qzdufnazgmpicpfuzkzc.supabase.co'||url.pathname!=='/auth/v1/verify'||url.username||url.password||url.hash)throw Error('Invalid staff sign-in link');
 const types=url.searchParams.getAll('type'),tokens=url.searchParams.getAll('token');
 if(types.length!==1||!['magiclink','email'].includes(types[0])||tokens.length!==1||!/^[A-Za-z0-9_-]{24,256}$/.test(tokens[0]))throw Error('Invalid staff sign-in link');
 return tokens[0];
}
