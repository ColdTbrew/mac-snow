#!/bin/bash
osascript -l JavaScript -e "ObjC.import('Foundation'); \$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately('com.coldtbrew.macsnow.$1', \$(), \$(), true)" >/dev/null
