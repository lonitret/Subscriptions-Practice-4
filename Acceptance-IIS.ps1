param([switch]$RestartPool)
$ErrorActionPreference='Stop'
$base='http://127.0.0.1:5197'
function Request-Api($method,$path,$status,$body=$null,$token=$null){
 $opt=@('-sS','--max-time','30','-X',$method,'-w',"`n%{http_code}")
 if($token){$opt+=@('-H',"Authorization: Bearer $token")}
 if($body){$opt+=@('--json','@-')}
 $r=@($body|ConvertTo-Json -Compress|curl.exe @opt "$base/api/$path")
 Write-Host "$method /api/$path -> $($r[-1]) (expected $status)"
 if($LASTEXITCODE -or $r[-1] -ne "$status"){throw 'Status mismatch'}
 if($status -ne 204){$r[0]|ConvertFrom-Json}
}
function Check-Result($ok,$msg){if(!$ok){throw $msg}; Write-Host "PASS | $msg"}
function New-Account {
 $user=@{email="$(New-Guid)@example.org";password=(New-Guid).ToString()}
 $null=Request-Api POST auth/register 201 $user
 return $user
}
Write-Host "IIS | 127.0.0.1:5197 | SubscriptionsPractice4"
 $d=[datetime]::UtcNow.Date;$today=$d.ToString('yyyy-MM-dd')
 $report="reports/expenses?from=$today&to=$today"
 $a=New-Account;$b=New-Account
 $ta=(Request-Api POST auth/login 200 $a).accessToken
 $tb=(Request-Api POST auth/login 200 $b).accessToken
 $item=@{name='Courses';amount=100;category='education';period='monthly';nextPaymentDate=$today}
 $sub=Request-Api POST subscriptions 201 $item $ta
 $path="subscriptions/$($sub.id)"
 $item.amount=149.99
 $null=Request-Api PUT $path 200 $item $ta
 $pay=@{dueDate=$today;paidOn=$today}
 $paid=Request-Api POST "$path/payments" 201 $pay $ta
 Check-Result ($paid.amount -eq 149.99 -and $paid.category -eq 'education') 'Updated price 149.99, education'
 $null=Request-Api POST "$path/payments" 409 $pay $ta
 $list=@(Request-Api GET subscriptions 200 $null $ta)
 Check-Result ($list.Count -eq 1 -and $list[0].nextPaymentDate -eq $d.AddMonths(1).ToString('yyyy-MM-dd')) 'Due date advanced exactly one month'
 $null=Request-Api GET "$path/payments" 404 $null $tb
 $null=Request-Api DELETE $path 404 $null $tb
 $empty=Request-Api GET $report 200 $null $tb
 Check-Result ($empty.total -eq 0 -and @(Request-Api GET subscriptions 200 $null $tb).Count -eq 0) 'Second user: empty list and zero expenses'
 $item.amount=300;$item.category='other';$item.nextPaymentDate=$list[0].nextPaymentDate
 $null=Request-Api PUT $path 200 $item $ta
 Request-Api DELETE $path 204 $null $ta
 Request-Api DELETE $path 204 $null $ta
 $pay.dueDate=$item.nextPaymentDate
 $null=Request-Api POST "$path/payments" 409 $pay $ta
 Write-Host 'Restart IIS application pool SubscriptionsPractice4'
 if ($RestartPool) {
   $appcmd="$env:windir\System32\inetsrv\appcmd.exe"
   & $appcmd stop apppool SubscriptionsPractice4
   if($LASTEXITCODE){throw 'Pool stop failed'}
   Start-Sleep 3
   & $appcmd start apppool SubscriptionsPractice4
   if($LASTEXITCODE){throw 'Pool start failed'}
 } else {
   $null=Read-Host 'Restart the pool in IIS Manager, then press Enter'
 }
 $ta=(Request-Api POST auth/login 200 $a).accessToken
 $final=@(Request-Api GET subscriptions 200 $null $ta)
 $history=@(Request-Api GET "$path/payments" 200 $null $ta)
 $tot=Request-Api GET $report 200 $null $ta
 Check-Result ($final.Count -eq 1 -and $final[0].isActive -eq $false -and $final[0].amount -eq 300) 'After restart: cancelled, current price 300'
 Check-Result ($history.Count -eq 1 -and $history[0].amount -eq 149.99 -and $history[0].category -eq 'education') 'One payment, original amount and category retained'
 $tot | ConvertTo-Json -Depth 4 -Compress | Write-Host
 Check-Result ($tot.total -eq 149.99 -and ($tot.byCategory.category -join ',') -eq 'entertainment,education,other' -and $tot.byCategory[0].amount -eq 0 -and $tot.byCategory[1].amount -eq 149.99 -and $tot.byCategory[2].amount -eq 0) 'Expenses 149.99; entertainment 0, education 149.99, other 0'
