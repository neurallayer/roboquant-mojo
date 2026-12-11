from std.testing import TestSuite

import unit.test_util 
import unit.test_money 
import unit.test_simbroker
import unit.test_csv
import unit.test_run
import unit.test_time
import unit.test_event

def main() raises:
    TestSuite.discover_tests[unit.test_util.cases]().run()
    TestSuite.discover_tests[unit.test_money.cases]().run()
    TestSuite.discover_tests[unit.test_simbroker.cases]().run()
    TestSuite.discover_tests[unit.test_csv.cases]().run()
    TestSuite.discover_tests[unit.test_run.cases]().run()
    TestSuite.discover_tests[unit.test_time.cases]().run()
    TestSuite.discover_tests[unit.test_event.cases]().run()