import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import { mockPreviewPlugin } from './hvigor-mock-preview';

export default {
    system: hapTasks,  /* Built-in plugin of Hvigor. It cannot be modified. */
    plugins:[mockPreviewPlugin()]         /* Custom plugin to extend the functionality of Hvigor. */
}
