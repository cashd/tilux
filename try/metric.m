#import <AppKit/AppKit.h>
#import <MetricKit/MetricKit.h>
#import <DeviceCheck/DeviceCheck.h>
static void say(NSString *s){ FILE*f=fopen("/tmp/metric.log","a"); fprintf(f,"%s\n",s.UTF8String); fclose(f);} 
@interface R:NSObject<MXMetricManagerSubscriber>@end
@implementation R
-(void)didReceiveDiagnosticPayloads:(NSArray<MXDiagnosticPayload*>*)p{ for(MXDiagnosticPayload*x in p){ say([NSString stringWithFormat:@"payload %@ - %@",x.timeStampBegin,x.timeStampEnd]); say([[NSString alloc]initWithData:x.JSONRepresentation encoding:4]);} }
@end
int main(int c,char**v){ static R*r; [NSApplication sharedApplication]; [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory]; r=[R new];
 say([NSString stringWithFormat:@"start %@ attest %d",NSDate.date,DCAppAttestService.sharedService.isSupported]);
 [MXMetricManager.sharedManager addSubscriber:r]; say([NSString stringWithFormat:@"past %lu",MXMetricManager.sharedManager.pastDiagnosticPayloads.count]);
 [DCAppAttestService.sharedService generateKeyWithCompletionHandler:^(NSString*k,NSError*e){ say([NSString stringWithFormat:@"key %@ error %@",k?@"made":@"none",e]); }];
 if(c>1&&!strcmp(v[1],"trap")) dispatch_after(dispatch_time(0,6*NSEC_PER_SEC),dispatch_get_main_queue(),^{ abort(); });
 [NSApp run]; }
