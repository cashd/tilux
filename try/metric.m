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
 [NSApp run]; }
