#import "NodeEngine.h"
#include <NodeMobile/NodeMobile.h>
#include <string>
#include <vector>

@implementation NodeEngine

+ (int)runWithArguments:(NSArray<NSString *> *)arguments {
    // libuv needs all arguments in one contiguous block.
    std::string block;
    std::vector<size_t> offsets;
    for (NSString *argument in arguments) {
        offsets.push_back(block.size());
        block.append(argument.UTF8String);
        block.push_back('\0');
    }
    std::vector<char *> argv;
    for (size_t offset : offsets) argv.push_back(&block[offset]);
    return node_start((int)argv.size(), argv.data());
}

@end
